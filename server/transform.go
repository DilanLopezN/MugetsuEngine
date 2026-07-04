package main

// Transformações (Trans do NIP: Modo Sábio, Modo Bijuu, etc.). É um buff
// TEMPORÁRIO: custa chakra (MP), dura um tempo, pode trocar o sprite e aumenta
// dano/defesa. Não persiste (reseta no logout). Catálogo editável.

const MaxTransforms = 50

type TransformDef struct {
	Num        int32  `json:"num"`
	Name       string `json:"name"`
	Sprite     int32  `json:"sprite"`     // sprite enquanto transformado (0 = mantém)
	DurationMs int32  `json:"durationMs"` // duração do efeito
	MPCost     int32  `json:"mpCost"`     // chakra para ativar
	ReqLevel   int32  `json:"reqLevel"`
	DmgPercent int32  `json:"dmgPercent"` // +% de dano (50 = +50%)
	DefBonus   int32  `json:"defBonus"`   // +proteção plana
	HpHeal     int32  `json:"hpHeal"`     // cura ao ativar
	Animation  int32  `json:"animation"`  // animação visual ao ativar
}

func defaultTransformDefs() map[int32]*TransformDef {
	return map[int32]*TransformDef{
		// Sprite > 0 troca a aparência enquanto transformado (assets/characters/<n>).
		// Ajuste o número p/ o sprite da forma que você quer (0 = mantém o atual).
		1: {Num: 1, Name: "Modo Sábio", Sprite: 36, DurationMs: 30000, MPCost: 30, ReqLevel: 5,
			DmgPercent: 50, DefBonus: 5, HpHeal: 50, Animation: 2},
		2: {Num: 2, Name: "Modo Bijuu", Sprite: 37, DurationMs: 20000, MPCost: 60, ReqLevel: 25,
			DmgPercent: 120, DefBonus: 12, HpHeal: 150, Animation: 2},
	}
}

// ---- (de)serialização (mesma ordem no Lua) ----
func writeTransformDef(b *Buffer, d *TransformDef) {
	b.WriteInt32(d.Num)
	b.WriteString(d.Name)
	b.WriteInt32(d.Sprite)
	b.WriteInt32(d.DurationMs)
	b.WriteInt32(d.MPCost)
	b.WriteInt32(d.ReqLevel)
	b.WriteInt32(d.DmgPercent)
	b.WriteInt32(d.DefBonus)
	b.WriteInt32(d.HpHeal)
	b.WriteInt32(d.Animation)
}

func readTransformDef(b *Buffer) *TransformDef {
	d := &TransformDef{}
	d.Num = b.ReadInt32()
	d.Name = b.ReadString()
	d.Sprite = b.ReadInt32()
	d.DurationMs = b.ReadInt32()
	d.MPCost = b.ReadInt32()
	d.ReqLevel = b.ReadInt32()
	d.DmgPercent = b.ReadInt32()
	d.DefBonus = b.ReadInt32()
	d.HpHeal = b.ReadInt32()
	d.Animation = b.ReadInt32()
	return d
}

func (g *Game) transformDefsPacket() []byte {
	b := NewBuffer()
	b.WriteInt32(S_TRANSFORM_DEFS)
	b.WriteInt32(MaxTransforms)
	for i := int32(1); i <= MaxTransforms; i++ {
		d := g.transformDefs[i]
		if d == nil {
			d = &TransformDef{Num: i}
		}
		writeTransformDef(b, d)
	}
	return frame(b)
}

func (g *Game) saveTransform(d *TransformDef) {
	if d == nil || d.Num < 1 || d.Num > MaxTransforms {
		return
	}
	g.transformDefs[d.Num] = d
	_ = g.store.SaveTransform(d.Num, d)
}

// ---- buffs aplicados no combate ----
func (p *Player) transformDef() *TransformDef {
	if p.transform == 0 || p._game == nil {
		return nil
	}
	return p._game.transformDefs[p.transform]
}
func (p *Player) dmgBonusPercent() int32 {
	if d := p.transformDef(); d != nil {
		return d.DmgPercent
	}
	return 0
}
func (p *Player) defBonus() int32 {
	if d := p.transformDef(); d != nil {
		return d.DefBonus
	}
	return 0
}

// ---- ativar / acabar ----
func (g *Game) doTransform(c *Client, num int32) {
	p := g.byClient[c]
	if p == nil {
		return
	}
	g.activateTransform(p, num, true)
}

func (g *Game) activateTransform(p *Player, num int32, charge bool) {
	if num == 0 || num == p.transform { // 0 ou re-cast da ativa = desativar
		g.endTransform(p, true)
		return
	}
	d := g.transformDefs[num]
	if d == nil || d.Name == "" {
		return
	}
	// ReqLevel só no caminho do painel (charge): o caminho de SPELL já validou
	// level/aprendizado no cast — e o test-mode de dev/convidado pula de propósito
	if charge && p.level < d.ReqLevel {
		p.send(alertPacket("Level insuficiente para " + d.Name + "."))
		return
	}
	if charge && p.mp < d.MPCost {
		p.send(actionMsg("EA insuficiente!", p.x, p.y, colRed))
		return
	}
	if charge {
		p.mp -= d.MPCost
	}
	// snapshot só quando nenhum outro (catálogo ou buff de spell) já guardou a base
	if p.baseSprite == 0 {
		p.baseSprite = p.sprite
	}
	p.transform = num
	p.transformUntil = nowMs() + int64(d.DurationMs)
	if d.Sprite > 0 {
		p.sprite = d.Sprite
	}
	if d.HpHeal > 0 {
		p.hp += d.HpHeal
		if p.hp > p.maxHp {
			p.hp = p.maxHp
		}
	}
	g.toMap(p.mapNum, actionMsg(p.name+" → "+d.Name+"!", p.x, p.y, colYellow), nil)
	if d.Animation > 0 {
		g.toMap(p.mapNum, entityAnimPacket(int32(p.index), d.Animation), nil)
	}
	p.send(vitalsPacket(p))
	p.send(playerDataPacket(p)) // o próprio aprende o sprite novo
	g.toMap(p.mapNum, playerDataPacket(p), p)
}

func (g *Game) endTransform(p *Player, notify bool) {
	if p.transform == 0 {
		return
	}
	p.transform = 0
	// só restaura se nenhuma transformação por spell segue ativa (ela restaura no fim dela)
	if !p.hasSpriteBuff() {
		if p.baseSprite > 0 {
			p.sprite = p.baseSprite
		}
		p.baseSprite = 0
	}
	if notify {
		p.send(actionMsg("Transformação acabou.", p.x, p.y, colCyan))
	}
	p.send(playerDataPacket(p))
	g.toMap(p.mapNum, playerDataPacket(p), p)
}

// transformTick acaba transformações expiradas (chamado pelo combatTick, ~1s).
func (g *Game) transformTick(now int64) {
	for _, p := range g.players {
		if p.transform != 0 && now >= p.transformUntil {
			g.endTransform(p, true)
		}
	}
}
