package main

// Spells/Jutsus: definições (SpellDef = porta do SpellRec do modTypes.bas),
// editáveis pelo Spell editor, aprendidas pelos players e lançadas no combate.

import "strconv"

// SpellDef espelha o SpellRec do VB6 (subconjunto pragmático, round-trip completo).
type SpellDef struct {
	Num          int32  `json:"num"`
	Name         string `json:"name"`
	Desc         string `json:"desc"`
	Sound        string `json:"sound"`
	Type         byte   `json:"type"`
	MPCost       int32  `json:"mpCost"`
	LevelReq     int32  `json:"levelReq"`
	ClassReq     int32  `json:"classReq"`
	CastTime     int32  `json:"castTime"` // ms
	CDTime       int32  `json:"cdTime"`   // ms (cooldown)
	Icon         int32  `json:"icon"`
	Map          int32  `json:"map"` // warp
	X            int32  `json:"x"`
	Y            int32  `json:"y"`
	Dir          byte   `json:"dir"`
	Vital        int32  `json:"vital"` // dano/cura
	Duration     int32  `json:"duration"`
	Interval     int32  `json:"interval"`
	Range        int32  `json:"range"`
	IsAoE        byte   `json:"isAoE"`
	AoE          int32  `json:"aoe"`
	CastAnim     int32  `json:"castAnim"`
	SpellAnim    int32  `json:"spellAnim"`
	StunDuration int32  `json:"stunDuration"`
	AccessReq    int32  `json:"accessReq"`
	BaseStat     byte   `json:"baseStat"`   // 0=nenhum, 1..5=Str/End/Int/Agi/Will escala o vital
	ReqTrans     byte   `json:"reqTrans"`   // transformação requerida (NIP)
	ReqDojutsu   byte   `json:"reqDojutsu"` // dojutsu requerido (NIP)
	ReqVila      byte   `json:"reqVila"`    // vila requerida (NIP)
	IsPush       byte   `json:"isPush"`     // empurra o alvo (1 tile) no acerto
	ProjSpeed    int32  `json:"projSpeed"`  // ms por tile do projétil (Reta); 0 = padrão
	PetNum       int32  `json:"petNum"`     // invocação (tipo Pet)
	// ---- Domínio (Type == SpellTypeDomain): zona persistente que buffa o dono,
	// causa dano por tick e amplifica magias. Teleporte usa Map/X/Y. ----
	DomainAnim      int32  `json:"domainAnim"`  // animação de permanência (fica em tela)
	DomainDur       int32  `json:"domainDur"`   // duração ativa (ms)
	DomainPlace     byte   `json:"domainPlace"` // 0=atrás do dono, 1=área em volta
	DomainOffX      int32  `json:"domainOffX"`  // posição da anim (px, frame view)
	DomainOffY      int32  `json:"domainOffY"`
	DomainScale     int32  `json:"domainScale"`     // escala da anim em % (100 = 1x)
	DomainStat      int32  `json:"domainStat"`      // bônus somado a cada atributo enquanto ativo
	DomainDot       int32  `json:"domainDot"`       // dano por tick nos oponentes
	DomainTickMs    int32  `json:"domainTickMs"`    // intervalo entre ticks (ms)
	DomainSpellPct  int32  `json:"domainSpellPct"`  // % a mais de dano nas outras magias
	DomainScript    int32  `json:"domainScript"`    // id de script (efeitos únicos futuros)
	DomainTeleMode  byte   `json:"domainTeleMode"`  // 0=não teleporta, 1=teleporta→anim, 2=anim→teleporta
	DomainFinalAnim int32  `json:"domainFinalAnim"` // anim que assume quando a de permanência termina (resto do tempo)
	DomainFixed     byte   `json:"domainFixed"`     // 1 = a anim NÃO segue o dono (fixa onde começou)
	DomainTickAnim  int32  `json:"domainTickAnim"`  // animação tocada a cada tick de dano
	DomainDmgReduce int32  `json:"domainDmgReduce"` // % de dano REDUZIDO p/ quem está no mapa do domínio (def.Map)
	Say             string `json:"say"`             // balão de fala mostrado durante o cast time
	Shape           byte   `json:"shape"`           // geometria do efeito: padrão/linha/cone/círculo
	RequireDomain   int32  `json:"requireDomain"`   // spell de domínio exigida; 0 = não exige
}

// cast em andamento (cast time): executa a magia quando finishAtMs chega.
type PendingCast struct {
	spellNum   int32
	finishAtMs int64
}

const (
	MaxSpells       = 350 // catálogo (editor) — ≥ MAX_SPELLS do NIP
	MaxPlayerSpells = 35  // spells aprendidas por player — ≥ MAX_PLAYER_SPELLS do NIP
)

// tipos de spell (SPELL_TYPE_* do modConstants)
const (
	SpellTypeDamageHP = 0
	SpellTypeDamageMP = 1
	SpellTypeHealHP   = 2
	SpellTypeHealMP   = 3
	SpellTypeWarp     = 4
	SpellTypeReta     = 5
	SpellTypeScript   = 6
	SpellTypePet      = 7
	SpellTypeArea     = 8
	SpellTypeDomain   = 9 // Expansão de Domínio: zona persistente (buff + DoT + amplifica magias)
	SpellTypeDash     = 10
	SpellTypeTrans    = 11
	SpellTypeDojutsu  = 12
)

const (
	SpellShapeDefault = 0
	SpellShapeLine    = 1 // faixa reta; em projéteis, AoE=1 => 3 projéteis lado a lado
	SpellShapeCone    = 2
	SpellShapeCircle  = 3
)

// catálogo padrão (jutsus de exemplo do NIP). Merge não-destrutivo no boot.
func defaultSpellDefs() map[int32]*SpellDef {
	return map[int32]*SpellDef{
		1: {Num: 1, Name: "Bola de Fogo", Desc: "Katon: lança uma bola de fogo à frente.", Type: SpellTypeDamageHP,
			MPCost: 8, LevelReq: 1, Vital: 20, Range: 4, Icon: 1, CDTime: 1500, SpellAnim: 1},
		2: {Num: 2, Name: "Cura Médica", Desc: "Iryo Ninjutsu: recupera o próprio HP.", Type: SpellTypeHealHP,
			MPCost: 12, LevelReq: 1, Vital: 35, Range: 0, Icon: 2, CDTime: 4000, SpellAnim: 2},
		3: {Num: 3, Name: "Rasengan", Desc: "Esfera giratória de chakra. Dano alto, curto alcance.", Type: SpellTypeDamageHP,
			MPCost: 20, LevelReq: 3, Vital: 45, Range: 1, Icon: 3, CDTime: 3500, SpellAnim: 3},
		4: {Num: 4, Name: "Drenar Chakra", Desc: "Reduz o chakra (MP) do alvo.", Type: SpellTypeDamageMP,
			MPCost: 5, LevelReq: 2, Vital: 20, Range: 3, Icon: 4, CDTime: 2500, SpellAnim: 4},
		5: {Num: 5, Name: "Foco de Chakra", Desc: "Recupera o próprio chakra (MP).", Type: SpellTypeHealMP,
			MPCost: 0, LevelReq: 1, Vital: 30, Range: 0, Icon: 5, CDTime: 6000, SpellAnim: 5},
		7: {Num: 7, Name: "Shuriken de Vento", Desc: "Fūton: dispara um projétil cortante que empurra e atordoa o 1º alvo no caminho.",
			Type: SpellTypeReta, MPCost: 6, LevelReq: 1, Vital: 15, Range: 6, Icon: 1, CDTime: 800, SpellAnim: 1,
			ProjSpeed: 70, IsPush: 1, StunDuration: 1000},
		8: {Num: 8, Name: "Senbon Envenenada", Desc: "Dano inicial + veneno que corrói o alvo por alguns segundos (DoT).",
			Type: SpellTypeDamageHP, MPCost: 10, LevelReq: 2, Vital: 10, Range: 4, Icon: 4, CDTime: 4000, SpellAnim: 1,
			Duration: 4000, Interval: 1000},
		9: {Num: 9, Name: "Regeneração", Desc: "Iryo: cura inicial + recupera HP aos poucos por alguns segundos (HoT).",
			Type: SpellTypeHealHP, MPCost: 14, LevelReq: 2, Vital: 15, Range: 0, Icon: 2, CDTime: 6000, SpellAnim: 2,
			Duration: 5000, Interval: 1000},
		6: {Num: 6, Name: "Domínio: Jardim Carmesim", Desc: "Expansão de Domínio: buffa, dana por tick e amplifica jutsus.",
			Type: SpellTypeDomain, MPCost: 30, LevelReq: 5, Icon: 6, CDTime: 20000, CastTime: 1800, CastAnim: 4, Range: 6, AoE: 3,
			Say:        "Expansão de Domínio!",
			DomainAnim: 10, DomainDur: 8000, DomainPlace: 1, DomainScale: 200, DomainStat: 5, DomainDot: 8,
			DomainTickMs: 1000, DomainSpellPct: 50, DomainTeleMode: 0},
		10: {Num: 10, Name: "Domínio Simples", Desc: "Cria um domínio simples: quem está na área ou mapa do domínio recebe 45% menos dano.",
			Type: SpellTypeDomain, MPCost: 20, LevelReq: 3, Icon: 6, CDTime: 15000, CastTime: 1000, CastAnim: 4, AoE: 3,
			Say: "Domínio Simples!", DomainAnim: 10, DomainDur: 8000, DomainPlace: 1, DomainScale: 150,
			DomainTeleMode: 0, DomainDmgReduce: 45},
	}
}

// spells iniciais que todo personagem novo aprende
func startingSpells() []int32 { return []int32{1, 2, 7} }

// (de)serialização — MESMA ordem do cliente (spelleditor.lua).
func writeSpellDef(b *Buffer, d *SpellDef) {
	b.WriteInt32(d.Num)
	b.WriteString(d.Name)
	b.WriteString(d.Desc)
	b.WriteString(d.Sound)
	b.WriteByte(d.Type)
	b.WriteInt32(d.MPCost)
	b.WriteInt32(d.LevelReq)
	b.WriteInt32(d.ClassReq)
	b.WriteInt32(d.CastTime)
	b.WriteInt32(d.CDTime)
	b.WriteInt32(d.Icon)
	b.WriteInt32(d.Map)
	b.WriteInt32(d.X)
	b.WriteInt32(d.Y)
	b.WriteByte(d.Dir)
	b.WriteInt32(d.Vital)
	b.WriteInt32(d.Duration)
	b.WriteInt32(d.Interval)
	b.WriteInt32(d.Range)
	b.WriteByte(d.IsAoE)
	b.WriteInt32(d.AoE)
	b.WriteInt32(d.CastAnim)
	b.WriteInt32(d.SpellAnim)
	b.WriteInt32(d.StunDuration)
	b.WriteInt32(d.AccessReq)
	b.WriteByte(d.BaseStat)
	b.WriteByte(d.ReqTrans)
	b.WriteByte(d.ReqDojutsu)
	b.WriteByte(d.ReqVila)
	b.WriteByte(d.IsPush)
	b.WriteInt32(d.PetNum)
	b.WriteInt32(d.DomainAnim)
	b.WriteInt32(d.DomainDur)
	b.WriteByte(d.DomainPlace)
	b.WriteInt32(d.DomainOffX)
	b.WriteInt32(d.DomainOffY)
	b.WriteInt32(d.DomainScale)
	b.WriteInt32(d.DomainStat)
	b.WriteInt32(d.DomainDot)
	b.WriteInt32(d.DomainTickMs)
	b.WriteInt32(d.DomainSpellPct)
	b.WriteInt32(d.DomainScript)
	b.WriteByte(d.DomainTeleMode)
	b.WriteInt32(d.DomainFinalAnim)
	b.WriteByte(d.DomainFixed)
	b.WriteInt32(d.DomainTickAnim)
	b.WriteString(d.Say)
	b.WriteInt32(d.ProjSpeed)
	b.WriteByte(d.Shape)
	b.WriteInt32(d.RequireDomain)
	b.WriteInt32(d.DomainDmgReduce)
}

func readSpellDef(b *Buffer) *SpellDef {
	d := &SpellDef{}
	d.Num = b.ReadInt32()
	d.Name = b.ReadString()
	d.Desc = b.ReadString()
	d.Sound = b.ReadString()
	d.Type = b.ReadByte()
	d.MPCost = b.ReadInt32()
	d.LevelReq = b.ReadInt32()
	d.ClassReq = b.ReadInt32()
	d.CastTime = b.ReadInt32()
	d.CDTime = b.ReadInt32()
	d.Icon = b.ReadInt32()
	d.Map = b.ReadInt32()
	d.X = b.ReadInt32()
	d.Y = b.ReadInt32()
	d.Dir = b.ReadByte()
	d.Vital = b.ReadInt32()
	d.Duration = b.ReadInt32()
	d.Interval = b.ReadInt32()
	d.Range = b.ReadInt32()
	d.IsAoE = b.ReadByte()
	d.AoE = b.ReadInt32()
	d.CastAnim = b.ReadInt32()
	d.SpellAnim = b.ReadInt32()
	d.StunDuration = b.ReadInt32()
	d.AccessReq = b.ReadInt32()
	d.BaseStat = b.ReadByte()
	d.ReqTrans = b.ReadByte()
	d.ReqDojutsu = b.ReadByte()
	d.ReqVila = b.ReadByte()
	d.IsPush = b.ReadByte()
	d.PetNum = b.ReadInt32()
	d.DomainAnim = b.ReadInt32()
	d.DomainDur = b.ReadInt32()
	d.DomainPlace = b.ReadByte()
	d.DomainOffX = b.ReadInt32()
	d.DomainOffY = b.ReadInt32()
	d.DomainScale = b.ReadInt32()
	d.DomainStat = b.ReadInt32()
	d.DomainDot = b.ReadInt32()
	d.DomainTickMs = b.ReadInt32()
	d.DomainSpellPct = b.ReadInt32()
	d.DomainScript = b.ReadInt32()
	d.DomainTeleMode = b.ReadByte()
	d.DomainFinalAnim = b.ReadInt32()
	d.DomainFixed = b.ReadByte()
	d.DomainTickAnim = b.ReadInt32()
	d.Say = b.ReadString()
	d.ProjSpeed = b.ReadInt32()
	d.Shape = b.ReadByte()
	d.RequireDomain = b.ReadInt32()
	d.DomainDmgReduce = b.ReadInt32()
	return d
}

// catálogo completo p/ o editor (1..MaxSpells, em ordem)
func (g *Game) spellDefsPacket() []byte {
	b := NewBuffer()
	b.WriteInt32(S_SPELL_DEFS)
	b.WriteInt32(MaxSpells)
	for i := int32(1); i <= MaxSpells; i++ {
		d := g.spellDefs[i]
		if d == nil {
			d = &SpellDef{Num: i}
		}
		writeSpellDef(b, d)
	}
	return frame(b)
}

// saveSpell atualiza a definição (em memória) e persiste de forma async.
func (g *Game) saveSpell(d *SpellDef) {
	if d == nil || d.Num < 1 || d.Num > MaxSpells {
		return
	}
	if existing := g.spellDefs[d.Num]; existing != nil {
		*existing = *d
	} else {
		g.spellDefs[d.Num] = d
	}
	cp := *g.spellDefs[d.Num]
	store := g.store
	go func() {
		if err := store.SaveSpell(cp.Num, &cp); err != nil {
			logf("erro salvando spell %d: %v", cp.Num, err)
		}
	}()
	logf("spell %d (%s) salva", d.Num, d.Name)
}

// ---- spells aprendidas pelo player ----

func (g *Game) initSpells(p *Player, acc *Account) {
	p.spellCD = make(map[int32]int64)
	if acc != nil && acc.Char != nil && len(acc.Char.Spells) > 0 {
		p.spells = append([]int32(nil), acc.Char.Spells...)
		return
	}
	for _, num := range startingSpells() {
		if g.spellDefs[num] != nil {
			p.spells = append(p.spells, num)
		}
	}
}

// learnSpell adiciona uma spell ao grimório do player (via item/quest). Retorna false se já tem/cheio.
func (g *Game) learnSpell(p *Player, num int32) bool {
	if g.spellDefs[num] == nil || len(p.spells) >= MaxPlayerSpells {
		return false
	}
	for _, s := range p.spells {
		if s == num {
			return false
		}
	}
	p.spells = append(p.spells, num)
	p.send(g.spellsPacket(p))
	if p.autoAddSpellToHotbar(num) { // novo jutsu cai no 1º slot livre do hotbar
		p.send(hotbarPacket(p))
	}
	return true
}

// S_SPELLS = lista aprendida com info p/ a hotbar (não precisa do catálogo completo)
func (g *Game) spellsPacket(p *Player) []byte {
	b := NewBuffer()
	b.WriteInt32(S_SPELLS)
	b.WriteInt32(int32(len(p.spells)))
	for _, num := range p.spells {
		d := g.spellDefs[num]
		if d == nil {
			d = &SpellDef{Num: num}
		}
		b.WriteInt32(d.Num)
		b.WriteString(d.Name)
		b.WriteInt32(d.Icon)
		b.WriteInt32(d.MPCost)
		b.WriteInt32(d.CDTime)
		b.WriteByte(d.Type)
	}
	return frame(b)
}

func spellCastPacket(casterIdx, spellNum, x, y int32, typ byte, spellAnim, castAnim int32) []byte {
	b := NewBuffer()
	b.WriteInt32(S_SPELL_CAST)
	b.WriteInt32(casterIdx)
	b.WriteInt32(spellNum)
	b.WriteInt32(x)
	b.WriteInt32(y)
	b.WriteByte(typ)
	b.WriteInt32(spellAnim) // animação no ponto de impacto
	b.WriteInt32(castAnim)  // animação no conjurador (ao lançar)
	return frame(b)
}

// ---- lançar spell ----

func stepDir(x, y int32, dir byte, n int32) (int32, int32) {
	switch dir {
	case DirUp:
		return x, y - n
	case DirDown:
		return x, y + n
	case DirLeft:
		return x - n, y
	case DirRight:
		return x + n, y
	}
	return x, y
}

// procura o 1º NPC vivo na direção que o player encara, até 'rng' tiles.
// Retorna o NPC (ou nil) e o ponto de impacto (fim do alcance se não achar).
// spellTargetAny varre os tiles à frente (1..rng) e retorna o PRIMEIRO alvo
// atingido: um NPC vivo OU um jogador que o conjurador pode atacar (PvP). No
// máximo um dos dois é não-nil. Retorna também o tile de impacto (último
// alcançado quando não acerta ninguém), usado p/ AoE e efeito visual.
func (g *Game) spellTargetAny(p *Player, rng int32) (*MapNpc, *Player, int32, int32) {
	fx, fy := p.x, p.y
	if rng < 1 {
		return nil, nil, p.x, p.y
	}
	for step := int32(1); step <= rng; step++ {
		nx, ny := stepDir(p.x, p.y, p.dir, step)
		for _, n := range g.mapNpcs[p.mapNum] {
			if n.alive && n.x == nx && n.y == ny {
				return n, nil, nx, ny
			}
		}
		for op := range g.mapPlayers[p.mapNum] {
			if op.x == nx && op.y == ny && g.canPvP(p, op) {
				return nil, op, nx, ny
			}
		}
		fx, fy = nx, ny
	}
	return nil, nil, fx, fy
}

type spellTile struct {
	x int32
	y int32
}

func addSpellTile(m *Map, seen map[[2]int32]bool, out *[]spellTile, x, y int32) {
	if m == nil || !m.InBounds(int(x), int(y)) {
		return
	}
	k := [2]int32{x, y}
	if seen[k] {
		return
	}
	seen[k] = true
	*out = append(*out, spellTile{x: x, y: y})
}

func (g *Game) areaSpellTiles(p *Player, def *SpellDef) ([]spellTile, int32, int32) {
	m := g.world.GetMap(p.mapNum)
	seen := make(map[[2]int32]bool)
	out := make([]spellTile, 0, 16)
	rng := def.Range
	if rng < 1 {
		rng = 1
	}
	radius := def.AoE
	if radius < 0 {
		radius = 0
	}
	if radius > 8 {
		radius = 8
	}
	add := func(x, y int32) { addSpellTile(m, seen, &out, x, y) }

	switch def.Shape {
	case SpellShapeLine:
		for dist := int32(1); dist <= rng; dist++ {
			cx, cy := stepDir(p.x, p.y, p.dir, dist)
			for lane := -radius; lane <= radius; lane++ {
				x, y := laneOffset(cx, cy, p.dir, lane)
				add(x, y)
			}
		}
		return out, p.x, p.y
	case SpellShapeCone:
		for dist := int32(1); dist <= rng; dist++ {
			cx, cy := stepDir(p.x, p.y, p.dir, dist)
			width := int32(0)
			if radius > 0 {
				width = (radius*dist + rng - 1) / rng
			}
			for lane := -width; lane <= width; lane++ {
				x, y := laneOffset(cx, cy, p.dir, lane)
				add(x, y)
			}
		}
		return out, p.x, p.y
	default:
		cx, cy := p.x, p.y
		if def.Range > 0 {
			_, _, cx, cy = g.spellTargetAny(p, rng)
		}
		if radius <= 0 {
			add(cx, cy)
		} else {
			for dx := -radius; dx <= radius; dx++ {
				for dy := -radius; dy <= radius; dy++ {
					if abs32(dx)+abs32(dy) <= radius {
						add(cx+dx, cy+dy)
					}
				}
			}
		}
		return out, cx, cy
	}
}

func tileSet(tiles []spellTile) map[[2]int32]bool {
	set := make(map[[2]int32]bool, len(tiles))
	for _, t := range tiles {
		set[[2]int32{t.x, t.y}] = true
	}
	return set
}

func (g *Game) applyAreaSpell(p *Player, def *SpellDef, tiles []spellTile, power int32) {
	if len(tiles) == 0 {
		return
	}
	area := tileSet(tiles)
	push := def.IsPush != 0
	for _, n := range g.mapNpcs[p.mapNum] {
		if n.alive && area[[2]int32{n.x, n.y}] {
			g.spellHitNpc(p, p.mapNum, n, power, def.StunDuration, push, p.dir)
			if def.Duration > 0 && n.alive {
				g.applyDoTNpc(p, p.mapNum, n, def, max32(1, power/2))
			}
		}
	}
	var victims []*Player
	for op := range g.mapPlayers[p.mapNum] {
		if area[[2]int32{op.x, op.y}] && g.canPvP(p, op) {
			victims = append(victims, op)
		}
	}
	for _, op := range victims {
		g.spellHitPlayer(p, op, power, def.StunDuration, push, p.dir)
		if def.Duration > 0 && g.players[op.index] == op && op.hp > 0 {
			g.applyDoTPlayer(p, op, def, max32(1, power/2))
		}
	}
}

func (g *Game) sendAreaSpellVisual(p *Player, def *SpellDef, tiles []spellTile, showCast bool) {
	castAnim := int32(0)
	if showCast {
		castAnim = def.CastAnim
	}
	for i, t := range tiles {
		ca := int32(0)
		if i == 0 {
			ca = castAnim
		}
		g.toMap(p.mapNum, spellCastPacket(int32(p.index), def.Num, t.x, t.y, def.Type, def.SpellAnim, ca), nil)
	}
}

func (g *Game) castSpell(c *Client, slot int32) {
	p := g.byClient[c]
	if p == nil || slot < 0 || int(slot) >= len(p.spells) {
		return
	}
	num := p.spells[slot]
	g.castSpellNum(p, num, false)
}

func (g *Game) castSpellNum(p *Player, num int32, testMode bool) {
	def := g.spellDefs[num]
	if def == nil || def.Name == "" {
		return
	}
	now := nowMs()
	if p.isStunned() {
		p.send(actionMsg("Atordoado!", p.x, p.y, colYellow))
		return
	}
	if p.casting != nil {
		p.send(actionMsg("Conjurando...", p.x, p.y, colWhite))
		return
	}
	if def.RequireDomain > 0 && !g.canCastInDomain(p, now, def.RequireDomain) {
		p.send(actionMsg("Você precisa estar no domínio para isso.", p.x, p.y, colCyan))
		return
	}
	if !testMode && p.level < def.LevelReq {
		p.send(actionMsg("Nível "+strconv.Itoa(int(def.LevelReq))+" para "+def.Name+".", p.x, p.y, colRed))
		return
	}
	if !testMode && p.spellCD != nil && now < p.spellCD[num] {
		p.send(actionMsg("Recarregando...", p.x, p.y, colWhite))
		return
	}
	if !testMode && p.mp < def.MPCost {
		p.send(actionMsg("Chakra insuficiente.", p.x, p.y, colCyan))
		return
	}
	// gasta MP e aplica cooldown
	if !testMode {
		p.mp -= def.MPCost
		if p.spellCD == nil {
			p.spellCD = make(map[int32]int64)
		}
		p.spellCD[num] = now + int64(def.CDTime)
	}

	// cast time: mostra a anim de cast + balão (say) e adia a execução da magia
	if def.CastTime > 0 {
		p.casting = &PendingCast{spellNum: num, finishAtMs: now + int64(def.CastTime)}
		p.send(vitalsPacket(p)) // reflete o MP gasto na hora (ou mantém em modo teste)
		g.toMap(p.mapNum, spellCastPacket(int32(p.index), num, p.x, p.y, def.Type, 0, def.CastAnim), nil)
		if def.Say != "" {
			g.toMap(p.mapNum, sayBubblePacket(int32(p.index), def.Say, def.CastTime), nil)
		}
		return
	}
	g.applySpell(p, def, true)
}

func (p *Player) inOwnActiveDomain(now int64, spellNum int32) bool {
	d := p.domain
	if d == nil || now >= d.endsAtMs {
		return false
	}
	if spellNum > 0 && d.spellNum != spellNum {
		return false
	}
	cx, cy := p.x, p.y
	if d.fixed {
		cx, cy = d.fixedX, d.fixedY
	}
	return abs32(p.x-cx)+abs32(p.y-cy) <= d.radius
}

// canCastInDomain: uma skill que exige o domínio `spellNum` pode ser conjurada
// enquanto o jogador estiver no MAPA configurado nessa magia de domínio
// (spellDefs[spellNum].Map) — ou, ainda, dentro da zona do domínio ativo.
func (g *Game) canCastInDomain(p *Player, now int64, spellNum int32) bool {
	if dd := g.spellDefs[spellNum]; dd != nil && dd.Map > 0 && p.mapNum == dd.Map {
		return true
	}
	return p.inOwnActiveDomain(now, spellNum)
}

func (g *Game) dashPlayer(p *Player, rng int32) (int32, int32) {
	if rng < 1 {
		rng = 1
	}
	if rng > 12 {
		rng = 12
	}
	m := g.world.GetMap(p.mapNum)
	if m == nil {
		return p.x, p.y
	}
	for i := int32(0); i < rng; i++ {
		nx, ny := stepDir(p.x, p.y, p.dir, 1)
		if !m.InBounds(int(nx), int(ny)) ||
			m.Blocked(int(p.x), int(p.y), p.dir, int(nx), int(ny)) ||
			g.resourceBlocked(p.mapNum, nx, ny) ||
			g.domainBlocked(p, p.mapNum, nx, ny) ||
			g.tileOccupied(p.mapNum, nx, ny, p, nil) {
			break
		}
		p.x, p.y = nx, ny
	}
	p.send(playerXY(p))
	g.toMap(p.mapNum, playerMovePacket(p), p)
	g.onStepTile(p, 0)
	return p.x, p.y
}

// castTick executa as magias cujo cast time terminou (chamado no combatTick).
func (g *Game) castTick(now int64) {
	for _, p := range g.players {
		if p.casting != nil && now >= p.casting.finishAtMs {
			def := g.spellDefs[p.casting.spellNum]
			p.casting = nil
			if def != nil && def.Name != "" {
				g.applySpell(p, def, false) // anim de cast já foi mostrada
			}
		}
	}
}

// applySpell aplica o efeito da magia. showCast = incluir a anim de cast no
// conjurador (true só quando NÃO houve cast time, senão ela já apareceu).
func (g *Game) applySpell(p *Player, def *SpellDef, showCast bool) {
	num := def.Num
	// dano/cura escala com o stat-base da spell (ou Inteligência por padrão)
	statIdx := StatInt
	if def.BaseStat >= 1 && def.BaseStat <= StatCount {
		statIdx = int(def.BaseStat) - 1
	}
	power := def.Vital + p.getStat(statIdx)/3
	// domínio ativo amplifica o dano das OUTRAS magias do dono
	if p.domain != nil && p.domain.spellPct != 0 {
		power = power * (100 + p.domain.spellPct) / 100
	}
	tx, ty := p.x, p.y
	var areaTiles []spellTile

	switch def.Type {
	case SpellTypeDomain:
		g.activateDomain(p, def)
	case SpellTypeHealHP:
		p.hp += power
		if p.hp > p.maxHp {
			p.hp = p.maxHp
		}
		g.toMap(p.mapNum, actionMsg("+"+strconv.Itoa(int(power)), p.x, p.y, colGreen), nil)
		if def.Duration > 0 { // HoT: cura ao longo do tempo (regeneração)
			g.applyHoT(p, def, max32(1, power/2))
		}
	case SpellTypeHealMP:
		p.mp += power
		if p.mp > p.maxMp {
			p.mp = p.maxMp
		}
		g.toMap(p.mapNum, actionMsg("+"+strconv.Itoa(int(power))+" chakra", p.x, p.y, colCyan), nil)
		if def.Duration > 0 {
			g.applyHoT(p, def, max32(1, power/2))
		}
	case SpellTypeWarp:
		if def.Map > 0 {
			g.warp(p, def.Map, int(def.X), int(def.Y))
		}
	case SpellTypeDash:
		tx, ty = g.dashPlayer(p, def.Range)
	case SpellTypeReta:
		// projétil que viaja em linha reta; o dano é resolvido quando ele acerta
		// (ver projectile.go). O visual fica por conta dos pacotes do projétil.
		g.spawnProjectile(p, def, power)
	case SpellTypeArea:
		areaTiles, tx, ty = g.areaSpellTiles(p, def)
		g.applyAreaSpell(p, def, areaTiles, power)
	case SpellTypeScript:
		// jutsu de script: dispara o efeito Go registrado (DomainScript = nº)
		g.runScript(p, def.DomainScript, def.Num)
	case SpellTypePet:
		g.activateSummon(p, def.PetNum, false)
		tx, ty = p.x, p.y
	case SpellTypeTrans:
		g.activateTransform(p, def.PetNum, false)
		tx, ty = p.x, p.y
	case SpellTypeDojutsu:
		g.activateDojutsu(p, def.PetNum, false)
		tx, ty = p.x, p.y
	default: // DamageHP / DamageMP: dano instantâneo em NPC OU player (PvP)
		rng := def.Range
		if rng < 1 {
			rng = 1
		}
		n, victim, ex, ey := g.spellTargetAny(p, rng)
		tx, ty = ex, ey
		push := def.IsPush != 0
		if n != nil {
			g.spellHitNpc(p, p.mapNum, n, power, def.StunDuration, push, p.dir)
			if def.Duration > 0 && n.alive { // DoT no alvo (veneno/queimadura)
				g.applyDoTNpc(p, p.mapNum, n, def, max32(1, power/2))
			}
		} else if victim != nil {
			g.spellHitPlayer(p, victim, power, def.StunDuration, push, p.dir)
			if def.Duration > 0 && g.players[victim.index] == victim && victim.hp > 0 {
				g.applyDoTPlayer(p, victim, def, max32(1, power/2))
			}
		}
		// AoE: respinga (metade do dano + mesmo status) ao redor do ponto de impacto
		if def.IsAoE != 0 && def.AoE > 0 {
			for _, nn := range g.mapNpcs[p.mapNum] {
				if nn.alive && nn != n && abs32(nn.x-tx)+abs32(nn.y-ty) <= def.AoE {
					g.spellHitNpc(p, p.mapNum, nn, power/2, def.StunDuration, push, p.dir)
				}
			}
			// coleta os alvos ANTES de aplicar dano: matar um player o teletransporta
			// (warp muta mapPlayers), o que não pode acontecer durante o range.
			var splash []*Player
			for op := range g.mapPlayers[p.mapNum] {
				if op != victim && g.canPvP(p, op) && abs32(op.x-tx)+abs32(op.y-ty) <= def.AoE {
					splash = append(splash, op)
				}
			}
			for _, op := range splash {
				g.spellHitPlayer(p, op, power/2, def.StunDuration, push, p.dir)
			}
		}
	}

	p.send(vitalsPacket(p))
	g.toMap(p.mapNum, playerVitalsPacket(p), p)
	if def.Type == SpellTypeReta {
		return // o projétil já manda o próprio visual (spawn + impacto no fim)
	}
	if def.Type == SpellTypeArea {
		g.sendAreaSpellVisual(p, def, areaTiles, showCast)
		return
	}
	// efeito visual p/ todos no mapa (cast anim só se não houve cast time)
	castAnim := int32(0)
	if showCast {
		castAnim = def.CastAnim
	}
	g.toMap(p.mapNum, spellCastPacket(int32(p.index), num, tx, ty, def.Type, def.SpellAnim, castAnim), nil)
}

func sayBubblePacket(idx int32, text string, durMs int32) []byte {
	b := NewBuffer()
	b.WriteInt32(S_SAY)
	b.WriteInt32(idx)
	b.WriteString(text)
	b.WriteInt32(durMs)
	return frame(b)
}
