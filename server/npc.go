package main

// NPCs: definições (NpcDef = porta do NpcRec do VB6, persistidas no DB e
// editáveis pelo NPC editor), instâncias por mapa e pacotes de rede.

// NpcDef espelha o NpcRec do modTypes.bas.
type NpcDef struct {
	Num           int32   `json:"num"`
	Name          string  `json:"name"`
	AttackSay     string  `json:"attackSay"`
	Sound         string  `json:"sound"`
	Sprite        int32   `json:"sprite"`
	SpawnSecs     int32   `json:"spawnSecs"`
	Behaviour     byte    `json:"behaviour"`
	Range         int32   `json:"range"`
	DropChance    int32   `json:"dropChance"`
	DropItem      int32   `json:"dropItem"`
	DropItemValue int32   `json:"dropItemValue"`
	Stat          [5]byte `json:"stat"`
	HP            int32   `json:"hp"`
	Exp           int32   `json:"exp"`
	Animation     int32   `json:"animation"`
	Damage        int32   `json:"damage"`
	Level         int32   `json:"level"`
	Script        byte    `json:"script"`
	AttackScript  byte    `json:"attackScript"`
	OnSightScript byte    `json:"onSightScript"`
	SpellAnim     int32   `json:"spellAnim"`
	SpellCD       int32   `json:"spellCD"`
	Shop          int32   `json:"shop"` // loja aberta ao interagir (NPC lojista)
	// IA de magia: até 3 magias que o NPC lança contra o alvo. CastSpells[i] =
	// número da spell (0 = vazio); CastEvery[i] = recarga em ms; CastRange =
	// distância máx. p/ conjurar (0 = usa Range).
	CastSpells [3]int32 `json:"castSpells"`
	CastEvery  [3]int32 `json:"castEvery"`
	CastRange  int32    `json:"castRange"`
}

func isAggressive(behaviour byte) bool {
	return behaviour == NpcAttackOnSight || behaviour == NpcGuard || behaviour == NpcBoss
}

// catálogo padrão (usado p/ semear o DB na 1ª vez)
func defaultNpcDefs() map[int32]*NpcDef {
	return map[int32]*NpcDef{
		1: {Num: 1, Name: "Bandido", Sprite: 15, HP: 40, Damage: 4, Range: 6, Behaviour: NpcAttackOnSight, Exp: 12, SpawnSecs: 6, Level: 2, DropItem: 3, DropChance: 2, DropItemValue: 15,
			CastSpells: [3]int32{1, 0, 0}, CastEvery: [3]int32{4000, 0, 0}, CastRange: 5}, // lança Bola de Fogo a cada 4s
		2: {Num: 2, Name: "Lobo", Sprite: 16, HP: 25, Damage: 3, Range: 5, Behaviour: NpcAttackOnSight, Exp: 8, SpawnSecs: 6, Level: 1, DropItem: 2, DropChance: 3, DropItemValue: 1},
		3: {Num: 3, Name: "Mercador", Sprite: 17, HP: 30, Damage: 0, Range: 0, Behaviour: NpcShopkeeper, Exp: 5, SpawnSecs: 10, Level: 1, Shop: 1},
	}
}

type MapNpc struct {
	slot         int
	def          *NpcDef
	x, y         int32
	dir          byte
	hp           int32
	alive        bool
	respawnAtMs  int64
	lastMoveMs   int64
	lastAttackMs int64
	stunnedUntil int64    // ms; enquanto now < isto, o NPC perde o turno (IA pausada)
	spellReadyMs [3]int64 // próximo instante (ms) em que cada slot de magia pode lançar
	dmgDebuffPct int32    // % no dano do NPC vindo de debuff de Técnica Inata (negativo enfraquece)
	debuffUntil  int64    // ms; validade do debuff acima
	sawTarget    bool     // já disparou o OnSightScript p/ o alvo atual?
	spawnX       int32
	spawnY       int32
	spawnDir     byte
	// invocação (pet): quando owner != nil, este NPC é um pet amigável que segue
	// o dono e ataca NPCs hostis. Não respawna; some na morte/logout/expiração.
	owner       *Player
	mapNum      int32 // mapa do pet (só usado p/ invocações)
	despawnAtMs int64
	despawned   bool
}

// spawnMapNpcs cria os NPCs do mapa a partir dos tiles NpcSpawn (Data1 = def).
func (g *Game) spawnMapNpcs(mapNum int32) {
	if g.spawnedMaps[mapNum] {
		return
	}
	g.spawnedMaps[mapNum] = true
	m := g.world.GetMap(mapNum)
	var list []*MapNpc
	slot := 0
	for x := 0; x <= int(m.MaxX); x++ {
		for y := 0; y <= int(m.MaxY); y++ {
			t := m.Tiles[x][y]
			if t.Type == AttrNpcSpawn && t.Data1 > 0 {
				def := g.npcDefs[t.Data1]
				if def == nil {
					continue
				}
				hp := def.HP
				if hp <= 0 {
					hp = 1
				}
				slot++
				list = append(list, &MapNpc{
					slot: slot, def: def, x: int32(x), y: int32(y), dir: byte(t.Data2),
					hp: hp, alive: true,
					spawnX: int32(x), spawnY: int32(y), spawnDir: byte(t.Data2),
				})
			}
		}
	}
	if list != nil {
		g.mapNpcs[mapNum] = list
		logf("mapa %d: %d NPCs spawnados", mapNum, len(list))
	}
}

// ---- (de)serialização da definição (editor) ----
func writeNpcDef(b *Buffer, d *NpcDef) {
	b.WriteInt32(d.Num)
	b.WriteString(d.Name)
	b.WriteString(d.AttackSay)
	b.WriteString(d.Sound)
	b.WriteInt32(d.Sprite)
	b.WriteInt32(d.SpawnSecs)
	b.WriteByte(d.Behaviour)
	b.WriteInt32(d.Range)
	b.WriteInt32(d.DropChance)
	b.WriteInt32(d.DropItem)
	b.WriteInt32(d.DropItemValue)
	for i := 0; i < 5; i++ {
		b.WriteByte(d.Stat[i])
	}
	b.WriteInt32(d.HP)
	b.WriteInt32(d.Exp)
	b.WriteInt32(d.Animation)
	b.WriteInt32(d.Damage)
	b.WriteInt32(d.Level)
	b.WriteByte(d.Script)
	b.WriteByte(d.AttackScript)
	b.WriteByte(d.OnSightScript)
	b.WriteInt32(d.SpellAnim)
	b.WriteInt32(d.SpellCD)
	b.WriteInt32(d.Shop)
	for i := 0; i < 3; i++ {
		b.WriteInt32(d.CastSpells[i])
		b.WriteInt32(d.CastEvery[i])
	}
	b.WriteInt32(d.CastRange)
}

func readNpcDef(b *Buffer) *NpcDef {
	d := &NpcDef{}
	d.Num = b.ReadInt32()
	d.Name = b.ReadString()
	d.AttackSay = b.ReadString()
	d.Sound = b.ReadString()
	d.Sprite = b.ReadInt32()
	d.SpawnSecs = b.ReadInt32()
	d.Behaviour = b.ReadByte()
	d.Range = b.ReadInt32()
	d.DropChance = b.ReadInt32()
	d.DropItem = b.ReadInt32()
	d.DropItemValue = b.ReadInt32()
	for i := 0; i < 5; i++ {
		d.Stat[i] = b.ReadByte()
	}
	d.HP = b.ReadInt32()
	d.Exp = b.ReadInt32()
	d.Animation = b.ReadInt32()
	d.Damage = b.ReadInt32()
	d.Level = b.ReadInt32()
	d.Script = b.ReadByte()
	d.AttackScript = b.ReadByte()
	d.OnSightScript = b.ReadByte()
	d.SpellAnim = b.ReadInt32()
	d.SpellCD = b.ReadInt32()
	d.Shop = b.ReadInt32()
	for i := 0; i < 3; i++ {
		d.CastSpells[i] = b.ReadInt32()
		d.CastEvery[i] = b.ReadInt32()
	}
	d.CastRange = b.ReadInt32()
	return d
}

// catálogo completo p/ o editor (1..MaxNpcs, em ordem)
func (g *Game) npcDefsPacket() []byte {
	b := NewBuffer()
	b.WriteInt32(S_NPC_DEFS)
	b.WriteInt32(MaxNpcs)
	for i := int32(1); i <= MaxNpcs; i++ {
		d := g.npcDefs[i]
		if d == nil {
			d = &NpcDef{Num: i}
		}
		writeNpcDef(b, d)
	}
	return frame(b)
}

// ---- pacotes das instâncias ----
func npcDataPacket(npcs []*MapNpc) []byte {
	b := NewBuffer()
	b.WriteInt32(S_NPC_DATA)
	n := 0
	for _, x := range npcs {
		if x.alive {
			n++
		}
	}
	b.WriteInt32(int32(n))
	for _, x := range npcs {
		if !x.alive {
			continue
		}
		b.WriteInt32(int32(x.slot))
		b.WriteInt32(x.def.Sprite)
		b.WriteString(x.def.Name)
		b.WriteInt32(x.x)
		b.WriteInt32(x.y)
		b.WriteByte(x.dir)
		b.WriteInt32(x.hp)
		b.WriteInt32(x.def.HP)
	}
	return frame(b)
}

func npcMovePacket(n *MapNpc) []byte {
	b := NewBuffer()
	b.WriteInt32(S_NPC_MOVE)
	b.WriteInt32(int32(n.slot))
	b.WriteInt32(n.x)
	b.WriteInt32(n.y)
	b.WriteByte(n.dir)
	return frame(b)
}

func npcVitalsPacket(n *MapNpc) []byte {
	b := NewBuffer()
	b.WriteInt32(S_NPC_VITALS)
	b.WriteInt32(int32(n.slot))
	b.WriteInt32(n.hp)
	b.WriteInt32(n.def.HP)
	return frame(b)
}

func npcDeadPacket(slot int) []byte {
	b := NewBuffer()
	b.WriteInt32(S_NPC_DEAD)
	b.WriteInt32(int32(slot))
	return frame(b)
}
