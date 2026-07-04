package main

// Projéteis (SpellTypeReta): técnicas inatas que viajam em linha reta, tile a tile, até
// acertar o PRIMEIRO alvo (NPC ou player em PvP) ou bater numa parede / esgotar
// o alcance. Espelha o ProjectileRec/SHandleProjectile do VB6, mas tile-based.
//
// O servidor é AUTORITATIVO: ele move o projétil e decide os acertos. O cliente
// só recebe o pacote de spawn (start, dir, alcance, velocidade, gráfico) e
// interpola o voo localmente; o pacote de fim corrige onde ele realmente parou
// (acerto antes do alcance máximo) e dispara a animação de impacto.

const (
	MaxMapProjectiles = 64 // teto de projéteis em voo por mapa (anti-flood)
	projMsPerTile     = 90 // velocidade padrão: ms para avançar 1 tile
)

// Projectile = um projétil em voo. Vive poucos centésimos de segundo.
type Projectile struct {
	id        int32
	owner     *Player
	mapNum    int32
	x, y      int32 // tile atual (avança 1 por passo)
	dir       byte
	spellNum  int32
	power     int32
	stun      int32 // ms de atordoamento no acerto (0 = nenhum)
	knock     byte  // deslocamento no acerto: KnockPush empurra / KnockPull atrai
	anim      int32 // SpellAnim (gráfico do projétil + impacto)
	remaining int32 // tiles restantes até esgotar o alcance
	speedMs   int32 // ms por tile (do SpellDef ou padrão)
	nextMs    int64 // próximo instante (ms) em que avança um tile
	dead      bool
}

func projectileSpawnPacket(pr *Projectile, speedMs int32) []byte {
	b := NewBuffer()
	b.WriteInt32(S_PROJECTILE)
	b.WriteInt32(pr.id)
	b.WriteInt32(int32(pr.owner.index))
	b.WriteInt32(pr.spellNum)
	b.WriteInt32(pr.x)
	b.WriteInt32(pr.y)
	b.WriteByte(pr.dir)
	b.WriteInt32(pr.remaining)
	b.WriteInt32(speedMs)
	b.WriteInt32(pr.anim)
	return frame(b)
}

func projectileEndPacket(pr *Projectile, hx, hy int32, hit bool) []byte {
	b := NewBuffer()
	b.WriteInt32(S_PROJECTILE_END)
	b.WriteInt32(pr.id)
	b.WriteInt32(hx)
	b.WriteInt32(hy)
	if hit {
		b.WriteByte(1)
	} else {
		b.WriteByte(0)
	}
	return frame(b)
}

func laneOffset(x, y int32, dir byte, lane int32) (int32, int32) {
	switch dir {
	case DirUp, DirDown:
		return x + lane, y
	case DirLeft, DirRight:
		return x, y + lane
	}
	return x, y
}

// spawnProjectile cria um ou mais projéteis na direção encarada. Forma Linha usa
// AoE como meia-largura: AoE=1 lança 3 projéteis lado a lado.
func (g *Game) spawnProjectile(p *Player, def *SpellDef, power int32) {
	rng := def.Range
	if rng < 1 {
		rng = 1
	}
	speed := def.ProjSpeed
	if speed < 30 { // 0 = padrão; piso evita projétil rápido demais p/ o cliente seguir
		speed = projMsPerTile
	}
	spread := int32(0)
	if def.Shape == SpellShapeLine && def.AoE > 0 {
		spread = def.AoE
		if spread > 5 {
			spread = 5
		}
	}
	for lane := -spread; lane <= spread; lane++ {
		g.spawnProjectileLane(p, def, power, rng, speed, lane)
	}
}

func (g *Game) spawnProjectileLane(p *Player, def *SpellDef, power, rng, speed, lane int32) {
	if len(g.projectiles[p.mapNum]) >= MaxMapProjectiles {
		return
	}
	sx, sy := laneOffset(p.x, p.y, p.dir, lane)
	m := g.world.GetMap(p.mapNum)
	if m == nil || !m.InBounds(int(sx), int(sy)) || g.resourceBlocked(p.mapNum, sx, sy) {
		return
	}
	g.projSeq++
	pr := &Projectile{
		id: g.projSeq, owner: p, mapNum: p.mapNum,
		x: sx, y: sy, dir: p.dir, spellNum: def.Num,
		power: power, stun: def.StunDuration, knock: knockOf(def),
		anim: def.SpellAnim, remaining: rng, speedMs: speed,
		nextMs: nowMs() + int64(speed),
	}
	g.projectiles[p.mapNum] = append(g.projectiles[p.mapNum], pr)
	g.toMap(p.mapNum, projectileSpawnPacket(pr, speed), nil)
}

func (g *Game) activeProjectile(p *Player, spellNum int32) *Projectile {
	for _, pr := range g.projectiles[p.mapNum] {
		if pr.owner == p && pr.spellNum == spellNum && !pr.dead {
			return pr
		}
	}
	return nil
}

func (g *Game) recastTeleportToProjectile(p *Player, def *SpellDef) bool {
	pr := g.activeProjectile(p, def.Num)
	if pr == nil {
		return false
	}
	m := g.world.GetMap(pr.mapNum)
	if m == nil || !m.InBounds(int(pr.x), int(pr.y)) ||
		g.resourceBlocked(pr.mapNum, pr.x, pr.y) ||
		g.tileOccupied(pr.mapNum, pr.x, pr.y, p, nil) {
		p.send(actionMsg("Destino bloqueado.", p.x, p.y, colRed))
		g.endProjectile(pr, pr.x, pr.y, false)
		g.projectiles[pr.mapNum] = compactProjectiles(g.projectiles[pr.mapNum])
		return true
	}
	if p.inShop > 0 {
		p.inShop = 0
		p.send(closeShopPacket())
	}
	if p.inBank {
		p.inBank = false
		p.send(closeBankPacket())
	}
	g.endProjectile(pr, pr.x, pr.y, false)
	g.projectiles[pr.mapNum] = compactProjectiles(g.projectiles[pr.mapNum])
	p.x, p.y = pr.x, pr.y
	if g.onStepTile(p, 0) {
		return true
	}
	p.send(playerXY(p))
	if !p.invisible {
		g.toMap(p.mapNum, playerMovePacket(p), p)
	}
	g.tryPickup(p)
	return true
}

// projectileTick avança todos os projéteis cujo timer estourou (chamado pelo
// combatTick a cada tick). Compacta a lista removendo os que terminaram.
func (g *Game) projectileTick(now int64) {
	for mapNum, list := range g.projectiles {
		if len(list) == 0 {
			continue
		}
		anyDead := false
		for _, pr := range list {
			// catch-up: se passou tempo p/ mais de 1 tile, avança vários passos.
			for !pr.dead && now >= pr.nextMs {
				g.stepProjectile(pr)
				pr.nextMs += int64(pr.speedMs)
			}
			if pr.dead {
				anyDead = true
			}
		}
		if anyDead {
			g.projectiles[mapNum] = compactProjectiles(list)
		}
	}
}

// stepProjectile move o projétil 1 tile e resolve colisão/alcance.
func (g *Game) stepProjectile(pr *Projectile) {
	// dono saiu do jogo no meio do voo: some sem efeito.
	if pr.owner == nil || g.players[pr.owner.index] != pr.owner {
		g.endProjectile(pr, pr.x, pr.y, false)
		return
	}
	nx, ny := stepDir(pr.x, pr.y, pr.dir, 1)
	m := g.world.GetMap(pr.mapNum)
	if m == nil || m.Blocked(int(pr.x), int(pr.y), pr.dir, int(nx), int(ny)) || g.resourceBlocked(pr.mapNum, nx, ny) {
		g.endProjectile(pr, pr.x, pr.y, false) // bateu numa parede / borda / recurso
		return
	}
	pr.x, pr.y = nx, ny
	// acerta o 1º NPC vivo no tile (dano + stun/push + DoT + respingo AoE)
	for _, n := range g.mapNpcs[pr.mapNum] {
		if n.alive && n.x == nx && n.y == ny {
			g.spellHitNpc(pr.owner, pr.mapNum, n, pr.spellNum, pr.power, pr.stun, pr.knock, pr.dir)
			if def := g.spellDefs[pr.spellNum]; def != nil {
				if def.Duration > 0 && n.alive { // veneno/queimadura na flecha
					g.applyDoTNpc(pr.owner, pr.mapNum, n, def, max32(1, pr.power/2))
				}
				// IsAoE: o projétil EXPLODE no impacto (Forma Linha usa o Raio
				// como meia-largura do leque, mas o respingo só sai com IsAoE)
				g.spellSplash(pr.owner, def, pr.mapNum, nx, ny, n, nil, pr.power, pr.knock)
			}
			g.endProjectile(pr, nx, ny, true)
			return
		}
	}
	// acerta o 1º player atacável (PvP) no tile. spellHitPlayer pode matar -> warp
	// -> muta mapPlayers; o return logo a seguir evita iterar depois disso.
	for op := range g.mapPlayers[pr.mapNum] {
		if op.x == nx && op.y == ny && g.canPvP(pr.owner, op) {
			g.spellHitPlayer(pr.owner, op, pr.spellNum, pr.power, pr.stun, pr.knock, pr.dir)
			if def := g.spellDefs[pr.spellNum]; def != nil {
				if def.Duration > 0 && g.players[op.index] == op && op.hp > 0 {
					g.applyDoTPlayer(pr.owner, op, def, max32(1, pr.power/2))
				}
				g.spellSplash(pr.owner, def, pr.mapNum, nx, ny, nil, op, pr.power, pr.knock)
			}
			g.endProjectile(pr, nx, ny, true)
			return
		}
	}
	if pr.remaining--; pr.remaining <= 0 {
		g.endProjectile(pr, nx, ny, false) // alcance esgotado sem acertar
	}
}

func (g *Game) endProjectile(pr *Projectile, hx, hy int32, hit bool) {
	if pr.dead {
		return
	}
	pr.dead = true
	g.toMap(pr.mapNum, projectileEndPacket(pr, hx, hy, hit), nil)
}

// removePlayerProjectiles encerra os projéteis de um player (ao warpar/sair),
// para não ficarem voando sem dono ou no mapa errado.
func (g *Game) removePlayerProjectiles(p *Player) {
	for mapNum, list := range g.projectiles {
		changed := false
		for _, pr := range list {
			if pr.owner == p && !pr.dead {
				g.endProjectile(pr, pr.x, pr.y, false)
				changed = true
			}
		}
		if changed {
			g.projectiles[mapNum] = compactProjectiles(list)
		}
	}
}

func compactProjectiles(list []*Projectile) []*Projectile {
	out := list[:0]
	for _, pr := range list {
		if !pr.dead {
			out = append(out, pr)
		}
	}
	return out
}
