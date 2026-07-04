package main

// Invocações (summons/pets do NIP: Sapo, Cobra, etc.). O pet é um NPC AMIGÁVEL
// dono de um jogador: segue o dono e ataca NPCs hostis próximos, dando EXP/drop
// ao dono (reusa o caminho de NPC, inclusive render no cliente). Some na
// morte/logout/expiração. Catálogo editável.

const MaxSummons = 50

type SummonDef struct {
	Num        int32  `json:"num"`
	Name       string `json:"name"`
	Sprite     int32  `json:"sprite"` // sprite do pet (sistema de NPC)
	HP         int32  `json:"hp"`
	Damage     int32  `json:"damage"`
	Level      int32  `json:"level"`
	Range      int32  `json:"range"`      // alcance p/ buscar inimigos
	DurationMs int32  `json:"durationMs"` // 0 = até morrer/logout
	MPCost     int32  `json:"mpCost"`
	ReqLevel   int32  `json:"reqLevel"`
}

func defaultSummonDefs() map[int32]*SummonDef {
	return map[int32]*SummonDef{
		1: {Num: 1, Name: "Sapo Invocado", Sprite: 16, HP: 60, Damage: 6, Level: 3,
			Range: 6, DurationMs: 60000, MPCost: 25, ReqLevel: 5},
		2: {Num: 2, Name: "Cobra Invocada", Sprite: 15, HP: 40, Damage: 10, Level: 5,
			Range: 7, DurationMs: 45000, MPCost: 35, ReqLevel: 15},
	}
}

// ---- (de)serialização (mesma ordem no Lua) ----
func writeSummonDef(b *Buffer, d *SummonDef) {
	b.WriteInt32(d.Num)
	b.WriteString(d.Name)
	b.WriteInt32(d.Sprite)
	b.WriteInt32(d.HP)
	b.WriteInt32(d.Damage)
	b.WriteInt32(d.Level)
	b.WriteInt32(d.Range)
	b.WriteInt32(d.DurationMs)
	b.WriteInt32(d.MPCost)
	b.WriteInt32(d.ReqLevel)
}

func readSummonDef(b *Buffer) *SummonDef {
	d := &SummonDef{}
	d.Num = b.ReadInt32()
	d.Name = b.ReadString()
	d.Sprite = b.ReadInt32()
	d.HP = b.ReadInt32()
	d.Damage = b.ReadInt32()
	d.Level = b.ReadInt32()
	d.Range = b.ReadInt32()
	d.DurationMs = b.ReadInt32()
	d.MPCost = b.ReadInt32()
	d.ReqLevel = b.ReadInt32()
	return d
}

func (g *Game) summonDefsPacket() []byte {
	b := NewBuffer()
	b.WriteInt32(S_SUMMON_DEFS)
	b.WriteInt32(MaxSummons)
	for i := int32(1); i <= MaxSummons; i++ {
		d := g.summonDefs[i]
		if d == nil {
			d = &SummonDef{Num: i}
		}
		writeSummonDef(b, d)
	}
	return frame(b)
}

func (g *Game) saveSummon(d *SummonDef) {
	if d == nil || d.Num < 1 || d.Num > MaxSummons {
		return
	}
	g.summonDefs[d.Num] = d
	_ = g.store.SaveSummon(d.Num, d)
}

// ---- invocar / dispensar ----
func (g *Game) doSummon(c *Client, num int32) {
	p := g.byClient[c]
	if p == nil {
		return
	}
	g.activateSummon(p, num, true)
}

func (g *Game) activateSummon(p *Player, num int32, charge bool) {
	if num == 0 { // dispensar
		g.removePet(p)
		p.send(actionMsg("Invocação dispensada.", p.x, p.y, colCyan))
		return
	}
	d := g.summonDefs[num]
	if d == nil || d.Name == "" {
		return
	}
	// ReqLevel só no caminho do painel (charge): spell/test-mode já validaram
	if charge && p.level < d.ReqLevel {
		p.send(alertPacket("Level insuficiente para invocar " + d.Name + "."))
		return
	}
	if charge && p.mp < d.MPCost {
		p.send(actionMsg("EA insuficiente!", p.x, p.y, colRed))
		return
	}
	if charge {
		p.mp -= d.MPCost
	}
	p.send(vitalsPacket(p))
	g.removePet(p) // troca: dispensa o pet anterior
	g.spawnPet(p, d)
}

func (g *Game) spawnPet(p *Player, d *SummonDef) {
	hp := d.HP
	if hp <= 0 {
		hp = 1
	}
	// NpcDef sintético para o pet usar o caminho de NPC (sprite/nome/render).
	npcDef := &NpcDef{Num: 0, Name: d.Name, Sprite: d.Sprite, HP: hp,
		Damage: d.Damage, Level: d.Level, Range: d.Range, Behaviour: NpcFriendly}
	g.summonSeq++
	pet := &MapNpc{
		slot: int(10000 + g.summonSeq), def: npcDef, x: p.x, y: p.y, dir: p.dir,
		hp: hp, alive: true, owner: p, mapNum: p.mapNum,
	}
	if d.DurationMs > 0 {
		pet.despawnAtMs = nowMs() + int64(d.DurationMs)
	}
	g.mapNpcs[p.mapNum] = append(g.mapNpcs[p.mapNum], pet)
	p.pet, p.petMap = pet, p.mapNum
	g.toMap(p.mapNum, npcDataPacket(g.mapNpcs[p.mapNum]), nil) // todos recebem o pet
	g.toMap(p.mapNum, actionMsg(p.name+" invocou "+d.Name+"!", p.x, p.y, colYellow), nil)
}

// removePet dispensa o pet do player AGORA (logout/dispensa/troca): marca,
// avisa o mapa e filtra a lista. Seguro fora da iteração do tick.
func (g *Game) removePet(p *Player) {
	if p.pet == nil {
		return
	}
	mp := p.petMap
	g.markPetDespawn(mp, p.pet)
	g.mapNpcs[mp] = filterDespawned(g.mapNpcs[mp])
	p.pet = nil
}

// markPetDespawn marca o pet como removido e avisa o cliente (S_NPC_DEAD). A
// remoção da slice é feita pelo chamador (tick ou removePet).
func (g *Game) markPetDespawn(mapNum int32, n *MapNpc) {
	if n.despawned {
		return
	}
	n.despawned = true
	n.alive = false
	if n.owner != nil {
		n.owner.pet = nil
		n.owner = nil
	}
	g.toMap(mapNum, npcDeadPacket(n.slot), nil)
}

func filterDespawned(npcs []*MapNpc) []*MapNpc {
	out := npcs[:0]
	for _, n := range npcs {
		if !n.despawned {
			out = append(out, n)
		}
	}
	return out
}

// petTick: IA do pet. Despawna se o dono sumiu/trocou de mapa/expirou; senão
// ataca o NPC hostil mais próximo ou segue o dono.
func (g *Game) petTick(mapNum int32, n *MapNpc, now int64) {
	o := n.owner
	if o == nil || g.byClient[o.client] == nil || o.mapNum != mapNum ||
		(n.despawnAtMs > 0 && now >= n.despawnAtMs) {
		g.markPetDespawn(mapNum, n)
		return
	}
	m := g.world.GetMap(mapNum)
	if target := g.nearestHostileNpc(mapNum, n.x, n.y, n.def.Range); target != nil {
		if abs32(target.x-n.x)+abs32(target.y-n.y) <= 1 {
			n.dir = dirToward(n.x, n.y, target.x, target.y)
			if now-n.lastAttackMs >= 900 {
				n.lastAttackMs = now
				g.toMap(mapNum, attackPacket(AttackerNpc, int32(n.slot)), nil)
				g.damageNpcBy(o, target, n.def.Damage, colCyan) // dono ganha EXP/drop/quest
			}
		} else if now-n.lastMoveMs >= 350 {
			n.lastMoveMs = now
			if g.npcStep(mapNum, n, &Player{x: target.x, y: target.y}, m) {
				g.toMap(mapNum, npcMovePacket(n), nil)
			}
		}
		return
	}
	// sem alvo: segue o dono se estiver longe
	if abs32(o.x-n.x)+abs32(o.y-n.y) > 2 && now-n.lastMoveMs >= 350 {
		n.lastMoveMs = now
		if g.npcStep(mapNum, n, o, m) {
			g.toMap(mapNum, npcMovePacket(n), nil)
		}
	}
}

// nearestHostileNpc: NPC inimigo (não-pet, vivo, com dano ou agressivo) mais próximo.
func (g *Game) nearestHostileNpc(mapNum, x, y, rng int32) *MapNpc {
	var best *MapNpc
	var bestD int32 = 1 << 30
	for _, n := range g.mapNpcs[mapNum] {
		if n.owner != nil || !n.alive {
			continue // pula pets e mortos
		}
		if n.def.Damage <= 0 && !isAggressive(n.def.Behaviour) {
			continue // NPCs pacíficos (lojista) não são alvo
		}
		d := abs32(n.x-x) + abs32(n.y-y)
		if d <= rng && d < bestD {
			bestD = d
			best = n
		}
	}
	return best
}
