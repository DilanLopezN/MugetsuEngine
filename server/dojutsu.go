package main

// Técnica ocular (Sharingan/Byakugan): habilidade ativável que liga um modo ocular
// temporário. Enquanto ativo dá ESQUIVA (Kawarimi: chance de substituir e negar
// o golpe) e, em alguns, REFLEXÃO (parte do dano físico volta ao atacante).
// Buff temporário (não persiste); catálogo padrão em memória (sem editor ainda).

import "strconv"

const MaxDojutsus = 20

// BoostKind: o que o dojutsu AUMENTA enquanto ativo (dojutsu = mudança de status).
const (
	BoostNone  = 0
	BoostStr   = 1 // = StatStr+1 ... (1..5 = atributos)
	BoostEnd   = 2
	BoostInt   = 3
	BoostAgi   = 4
	BoostWill  = 5
	BoostMaxHP = 6
	BoostMaxMP = 7
)

type DojutsuDef struct {
	Num        int32  `json:"num"`
	Name       string `json:"name"`
	DurationMs int32  `json:"durationMs"`
	MPCost     int32  `json:"mpCost"`
	ReqLevel   int32  `json:"reqLevel"`
	DodgePct   int32  `json:"dodgePct"`   // % de esquiva (Kawarimi) enquanto ativo
	ReflectPct int32  `json:"reflectPct"` // % do dano melee refletido ao atacante
	CDTimeMs   int32  `json:"cdTime"`     // recarga
	Anim       int32  `json:"anim"`       // animação ao ativar
	// dojutsu = mudança de status: aumenta UM alvo enquanto ativo
	BoostKind   byte  `json:"boostKind"`   // 0=nenhum,1=Str,2=End,3=Int,4=Agi,5=Will,6=MaxHP,7=MaxMP
	BoostAmount int32 `json:"boostAmount"` // quanto aumenta
}

func defaultDojutsuDefs() map[int32]*DojutsuDef {
	return map[int32]*DojutsuDef{
		1: {Num: 1, Name: "Sharingan", DurationMs: 10000, MPCost: 25, ReqLevel: 10,
			DodgePct: 35, ReflectPct: 20, CDTimeMs: 25000, Anim: 2, BoostKind: BoostAgi, BoostAmount: 5},
		2: {Num: 2, Name: "Byakugan", DurationMs: 12000, MPCost: 30, ReqLevel: 15,
			DodgePct: 45, ReflectPct: 0, CDTimeMs: 30000, Anim: 2, BoostKind: BoostMaxMP, BoostAmount: 50},
	}
}

func writeDojutsuDef(b *Buffer, d *DojutsuDef) {
	b.WriteInt32(d.Num)
	b.WriteString(d.Name)
	b.WriteInt32(d.DurationMs)
	b.WriteInt32(d.MPCost)
	b.WriteInt32(d.ReqLevel)
	b.WriteInt32(d.DodgePct)
	b.WriteInt32(d.ReflectPct)
	b.WriteInt32(d.Anim)
	b.WriteInt32(d.CDTimeMs)
	b.WriteByte(d.BoostKind)
	b.WriteInt32(d.BoostAmount)
}

func readDojutsuDef(b *Buffer) *DojutsuDef {
	d := &DojutsuDef{}
	d.Num = b.ReadInt32()
	d.Name = b.ReadString()
	d.DurationMs = b.ReadInt32()
	d.MPCost = b.ReadInt32()
	d.ReqLevel = b.ReadInt32()
	d.DodgePct = b.ReadInt32()
	d.ReflectPct = b.ReadInt32()
	d.Anim = b.ReadInt32()
	d.CDTimeMs = b.ReadInt32()
	d.BoostKind = b.ReadByte()
	d.BoostAmount = b.ReadInt32()
	return d
}

func (g *Game) saveDojutsu(d *DojutsuDef) {
	if d == nil || d.Num < 1 || d.Num > MaxDojutsus {
		return
	}
	g.dojutsuDefs[d.Num] = d
	_ = g.store.SaveDojutsu(d.Num, d)
}

func (g *Game) dojutsuDefsPacket() []byte {
	b := NewBuffer()
	b.WriteInt32(S_DOJUTSU_DEFS)
	b.WriteInt32(MaxDojutsus)
	for i := int32(1); i <= MaxDojutsus; i++ {
		d := g.dojutsuDefs[i]
		if d == nil {
			d = &DojutsuDef{Num: i}
		}
		writeDojutsuDef(b, d)
	}
	return frame(b)
}

// ---- ativar / desativar ----
func (g *Game) doDojutsu(c *Client, num int32) {
	p := g.byClient[c]
	if p == nil {
		return
	}
	g.activateDojutsu(p, num, true)
}

func (g *Game) activateDojutsu(p *Player, num int32, charge bool) {
	if num == 0 || num == p.dojutsu { // 0 ou re-cast do ativo = desativar
		g.endDojutsu(p, true)
		return
	}
	d := g.dojutsuDefs[num]
	if d == nil || d.Name == "" {
		return
	}
	// ReqLevel só no caminho do painel (charge): spell/test-mode já validaram
	if charge && p.level < d.ReqLevel {
		p.send(alertPacket("Level insuficiente para " + d.Name + "."))
		return
	}
	now := nowMs()
	if charge && now < p.dojutsuCD {
		p.send(actionMsg("Técnica ocular recarregando...", p.x, p.y, colWhite))
		return
	}
	if charge && p.mp < d.MPCost {
		p.send(actionMsg("EA insuficiente!", p.x, p.y, colRed))
		return
	}
	if charge {
		p.mp -= d.MPCost
	}
	p.dojutsu = num
	p.dojutsuUntil = now + int64(d.DurationMs)
	p.dojutsuDodge = d.DodgePct
	p.dojutsuReflect = d.ReflectPct
	p.dojutsuBoost = d.BoostKind
	p.dojutsuBoostAmt = d.BoostAmount
	if charge {
		p.dojutsuCD = now + int64(d.CDTimeMs)
	}
	g.toMap(p.mapNum, actionMsg(p.name+" → "+d.Name+"!", p.x, p.y, colYellow), nil)
	if d.Anim > 0 {
		g.toMap(p.mapNum, entityAnimPacket(int32(p.index), d.Anim), nil)
	}
	g.recalcVitals(p) // reflete boost de maxHP/maxMP e atualiza o HUD
	g.sendStats(p)    // reflete boost de atributo no HUD
}

func (g *Game) endDojutsu(p *Player, notify bool) {
	if p.dojutsu == 0 {
		return
	}
	p.dojutsu = 0
	p.dojutsuBoost, p.dojutsuBoostAmt = 0, 0
	g.recalcVitals(p) // remove boost de maxHP/maxMP
	g.sendStats(p)    // remove boost de atributo do HUD
	if notify {
		p.send(actionMsg("Técnica ocular desativada.", p.x, p.y, colCyan))
	}
}

// dojutsuTick desativa dojutsus expirados (chamado ~1s no combatTick).
func (g *Game) dojutsuTick(now int64) {
	for _, p := range g.players {
		if p.dojutsu != 0 && now >= p.dojutsuUntil {
			g.endDojutsu(p, true)
		}
	}
}

// playerDodges: enquanto o dojutsu está ativo, rola a esquiva (Kawarimi). Em
// sucesso, mostra "Substituição!" e o chamador deve NEGAR o golpe.
func (g *Game) playerDodges(p *Player) bool {
	if p.dojutsu == 0 || p.dojutsuDodge <= 0 || nowMs() >= p.dojutsuUntil {
		return false
	}
	if prng()%100 < p.dojutsuDodge {
		g.toMap(p.mapNum, actionMsg("Substituição!", p.x, p.y, colCyan), nil)
		return true
	}
	return false
}

// dojutsuReflectTo devolve parte do dano físico ao atacante (se o alvo tem
// reflexão ativa). Usado no melee PvP.
func (g *Game) dojutsuReflectTo(target, attacker *Player, dmg int32) {
	if attacker == nil || target.dojutsu == 0 || target.dojutsuReflect <= 0 || nowMs() >= target.dojutsuUntil {
		return
	}
	r := dmg * target.dojutsuReflect / 100
	if r < 1 {
		return
	}
	attacker.hp -= r
	g.toMap(attacker.mapNum, actionMsg("Refletido -"+strconv.Itoa(int(r)), attacker.x, attacker.y, colRed), nil)
	if attacker.hp <= 0 {
		g.onPvPKill(target, attacker)
		return
	}
	attacker.send(vitalsPacket(attacker))
	g.toMap(attacker.mapNum, playerVitalsPacket(attacker), attacker)
}
