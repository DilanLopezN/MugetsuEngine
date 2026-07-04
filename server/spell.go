package main

// Técnicas inatas/Spells: definições (SpellDef = porta do SpellRec do modTypes.bas),
// editáveis pelo Spell editor, aprendidas pelos players e lançadas no combate.

import (
	"strconv"
)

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
	ReqDojutsu   byte   `json:"reqDojutsu"` // técnica ocular requerida (NIP)
	ReqVila      byte   `json:"reqVila"`    // vila requerida (NIP)
	IsPush       byte   `json:"isPush"`     // empurra o alvo (1 tile) no acerto
	ProjSpeed    int32  `json:"projSpeed"`  // ms por tile do projétil (Reta); 0 = padrão
	RecastTele   byte   `json:"recastTele"` // Reta: recastar com o projétil em voo teleporta até ele
	PetNum       int32  `json:"petNum"`     // invocação (tipo Pet)
	// ---- Domínio (Type == SpellTypeDomain): zona persistente que buffa o dono,
	// causa dano por tick e amplifica magias. Teleporte usa Map/X/Y. ----
	DomainAnim      int32  `json:"domainAnim"`  // animação de permanência (fica em tela)
	DomainDur       int32  `json:"domainDur"`   // duração ativa (ms)
	DomainPlace     byte   `json:"domainPlace"` // 0=atrás do dono, 1=área em volta, 2=saindo de cima dele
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
	RequireInata    int32  `json:"requireInata"`    // técnica inata ativa exigida; 0 = não exige
	// ---- Buff/Debuff (Técnica Inata, Type==SpellTypeInata) e Transformação por spell
	// (Type==SpellTypeTrans). Percentuais com sinal: buff em si usa positivos p/
	// fortalecer (BuffCostPct negativo REDUZ o custo); debuff no inimigo usa
	// negativos p/ enfraquecer. ----
	BuffTarget  byte  `json:"buffTarget"`  // 0 = em si (buff), 1 = inimigo à frente (debuff)
	BuffDurMs   int32 `json:"buffDurMs"`   // duração do buff/transformação (ms)
	BuffHPPct   int32 `json:"buffHPPct"`   // % de HP máximo (+/-)
	BuffMPPct   int32 `json:"buffMPPct"`   // % de EA máxima (+/-)
	BuffCostPct int32 `json:"buffCostPct"` // % no custo de EA das spells (-70 = gasta 70% menos)
	BuffDmgPct  int32 `json:"buffDmgPct"`  // % no dano causado (+/-)
	BuffStatPct int32 `json:"buffStatPct"` // % nos 5 atributos (+/-)
	TransSprite int32 `json:"transSprite"` // sprite do personagem durante a transformação (0 = mantém)
	// ---- Consumo progressivo (curas): cada cast dentro da janela aumenta o custo ----
	CostRampPct   int32 `json:"costRampPct"`   // +% de custo por cast consecutivo (0 = desligado)
	CostRampReset int32 `json:"costRampReset"` // ms sem castar p/ resetar (0 = 10000)
	// ---- Combo: acertar todas as spells listadas no mesmo alvo dentro da janela
	// faz o golpe que fecha o combo sair crítico ----
	ComboOn      byte  `json:"comboOn"`
	ComboSpell1  int32 `json:"comboSpell1"`
	ComboSpell2  int32 `json:"comboSpell2"`
	ComboSpell3  int32 `json:"comboSpell3"`
	ComboTimeMs  int32 `json:"comboTimeMs"`  // janela p/ acertar todas (0 = 4000)
	ComboCritPct int32 `json:"comboCritPct"` // +% de dano no golpe que fecha (0 = 50)
	// ---- Kokusen (Type==SpellTypeKokusen): dano normal com chance 1/N de "acerto
	// verdadeiro"; no acerto, buff ACUMULATIVO de EA máx/custo e a chance melhora ----
	KokChance     int32 `json:"kokChance"`     // N da chance 1/N por cast (0 = 5)
	KokChanceStep int32 `json:"kokChanceStep"` // quanto o N cai por acerto acumulado (0 = 1)
	KokEAPct      int32 `json:"kokEAPct"`      // +% de EA máx por acúmulo (20 = 120% no 1º)
	KokCostPct    int32 `json:"kokCostPct"`    // -% de custo de EA por acúmulo
	KokDurMs      int32 `json:"kokDurMs"`      // duração do buff (0 = até morrer/sair)
	KokMaxStacks  int32 `json:"kokMaxStacks"`  // teto de acúmulos (0 = sem teto)
	KokAnim       int32 `json:"kokAnim"`       // animação extra no acerto verdadeiro
	// ---- custo/dano percentuais e combo incremental ----
	MPCostPct   int32   `json:"mpCostPct"`             // custo extra = % da EA MÁXIMA do conjurador (2 = +2%)
	VitalPct    int32   `json:"vitalPct"`              // dano extra = % da VIDA MÁXIMA do alvo por acerto
	ComboSpells []int32 `json:"comboSpells,omitempty"` // lista incremental do combo (substitui ComboSpell1..3)
	ExecutePct  int32   `json:"executePct"`            // execução: mata o alvo se ele estiver com ≤ X% de vida
	IsPull      byte    `json:"isPull"`                // ATRAI o alvo em direção ao conjurador no acerto (oposto de IsPush)
	AuraSlowPct int32   `json:"auraSlowPct"`           // aura Mugen: % de desaceleração p/ players no raio (AoE) enquanto o buff durar
	PullTiles   int32   `json:"pullTiles"`             // quantos tiles o Empurra/Atrai desloca (0 = 1); para em parede/entidade
	// ---- Dash (Type == SpellTypeDash): com Vital > 0 o avanço ATRAVESSA
	// entidades ferindo cada uma; SpellAnim vira rastro (toca em cada tile). ----
	DashTrail   byte  `json:"dashTrail"`   // "dano ao passar": arma os tiles do rastro
	DashTrailMs int32 `json:"dashTrailMs"` // validade do rastro armado (ms; 0 = 2000)
	EarCost     int32 `json:"earCost"`     // custo em EAR (3º vital), somado ao custo de EA
}

const MaxComboSpells = 16 // teto de spells num combo (sanidade do wire)

// BaseStat 6..8: escalas extras além dos 5 atributos (÷3)
const (
	BaseStatMaxHP  = 6 // vital += HP máximo ÷ 10
	BaseStatMaxEA  = 7 // vital += EA máxima ÷ 10
	BaseStatRefine = 8 // vital += refinamento de domínio (×1)
	BaseStatMaxEAR = 9 // vital += EAR máxima ÷ 10
)

// cast em andamento (cast time): executa a magia quando finishAtMs chega.
type PendingCast struct {
	spellNum   int32
	finishAtMs int64
}

const (
	MaxSpells       = 350 // catálogo (editor) — ≥ MAX_SPELLS do NIP
	MaxPlayerSpells = 35  // legado; o grimório novo usa slice sem teto fixo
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
	SpellTypeInata    = 12 // Técnica Inata (ex-Técnica Ocular): buff em si / debuff no inimigo
	SpellTypeKokusen  = 13 // dano normal + chance 1/N de acerto verdadeiro (buff acumulativo)
	SpellTypeSimpleD   = 14 // Domínio Simples: duelo de EA contra domínio inimigo (ver domain.go)
	SpellTypeTarget    = 15 // Alvo: dano direto no alvo SELECIONADO (C_TARGET), qualquer direção
	SpellTypeDamageEar = 16 // queima a EAR do alvo (player; NPC não tem EAR e toma na vida)
	SpellTypeHealEar   = 17 // recupera a EAR (própria ou do aliado marcado, como as curas)
)

const (
	SpellShapeDefault = 0
	SpellShapeLine    = 1 // faixa reta; em projéteis, AoE=1 => 3 projéteis lado a lado
	SpellShapeCone    = 2
	SpellShapeCircle  = 3
)

// catálogo padrão (técnicas inatas de exemplo do NIP). Merge não-destrutivo no boot.
func defaultSpellDefs() map[int32]*SpellDef {
	return map[int32]*SpellDef{
		1: {Num: 1, Name: "Bola de Fogo", Desc: "Katon: lança uma bola de fogo à frente.", Type: SpellTypeDamageHP,
			MPCost: 8, LevelReq: 1, Vital: 20, Range: 4, Icon: 1, CDTime: 1500, SpellAnim: 1},
		2: {Num: 2, Name: "Cura Médica", Desc: "Técnica Médica: recupera o próprio HP.", Type: SpellTypeHealHP,
			MPCost: 12, LevelReq: 1, Vital: 35, Range: 0, Icon: 2, CDTime: 4000, SpellAnim: 2},
		3: {Num: 3, Name: "Rasengan", Desc: "Esfera giratória de EA. Dano alto, curto alcance.", Type: SpellTypeDamageHP,
			MPCost: 20, LevelReq: 3, Vital: 45, Range: 1, Icon: 3, CDTime: 3500, SpellAnim: 3},
		4: {Num: 4, Name: "Drenar EA", Desc: "Reduz a Energia Amaldiçoada do alvo.", Type: SpellTypeDamageMP,
			MPCost: 5, LevelReq: 2, Vital: 20, Range: 3, Icon: 4, CDTime: 2500, SpellAnim: 4},
		5: {Num: 5, Name: "Foco de EA", Desc: "Recupera a própria Energia Amaldiçoada.", Type: SpellTypeHealMP,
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
		6: {Num: 6, Name: "Domínio: Jardim Carmesim", Desc: "Expansão de Domínio: buffa, dana por tick e amplifica técnicas inatas.",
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
	b.WriteInt32(d.RequireInata)
	b.WriteInt32(d.DomainDmgReduce)
	b.WriteByte(d.RecastTele)
	b.WriteByte(d.BuffTarget)
	b.WriteInt32(d.BuffDurMs)
	b.WriteInt32(d.BuffHPPct)
	b.WriteInt32(d.BuffMPPct)
	b.WriteInt32(d.BuffCostPct)
	b.WriteInt32(d.BuffDmgPct)
	b.WriteInt32(d.BuffStatPct)
	b.WriteInt32(d.TransSprite)
	b.WriteInt32(d.CostRampPct)
	b.WriteInt32(d.CostRampReset)
	b.WriteByte(d.ComboOn)
	b.WriteInt32(d.ComboSpell1)
	b.WriteInt32(d.ComboSpell2)
	b.WriteInt32(d.ComboSpell3)
	b.WriteInt32(d.ComboTimeMs)
	b.WriteInt32(d.ComboCritPct)
	b.WriteInt32(d.KokChance)
	b.WriteInt32(d.KokChanceStep)
	b.WriteInt32(d.KokEAPct)
	b.WriteInt32(d.KokCostPct)
	b.WriteInt32(d.KokDurMs)
	b.WriteInt32(d.KokMaxStacks)
	b.WriteInt32(d.KokAnim)
	b.WriteInt32(d.MPCostPct)
	b.WriteInt32(d.VitalPct)
	b.WriteInt32(int32(len(d.ComboSpells)))
	for _, s := range d.ComboSpells {
		b.WriteInt32(s)
	}
	b.WriteInt32(d.ExecutePct)
	b.WriteByte(d.IsPull)
	b.WriteInt32(d.AuraSlowPct)
	b.WriteInt32(d.PullTiles)
	b.WriteByte(d.DashTrail)
	b.WriteInt32(d.DashTrailMs)
	b.WriteInt32(d.EarCost)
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
	d.RequireInata = b.ReadInt32()
	d.DomainDmgReduce = b.ReadInt32()
	d.RecastTele = b.ReadByte()
	d.BuffTarget = b.ReadByte()
	d.BuffDurMs = b.ReadInt32()
	d.BuffHPPct = b.ReadInt32()
	d.BuffMPPct = b.ReadInt32()
	d.BuffCostPct = b.ReadInt32()
	d.BuffDmgPct = b.ReadInt32()
	d.BuffStatPct = b.ReadInt32()
	d.TransSprite = b.ReadInt32()
	d.CostRampPct = b.ReadInt32()
	d.CostRampReset = b.ReadInt32()
	d.ComboOn = b.ReadByte()
	d.ComboSpell1 = b.ReadInt32()
	d.ComboSpell2 = b.ReadInt32()
	d.ComboSpell3 = b.ReadInt32()
	d.ComboTimeMs = b.ReadInt32()
	d.ComboCritPct = b.ReadInt32()
	d.KokChance = b.ReadInt32()
	d.KokChanceStep = b.ReadInt32()
	d.KokEAPct = b.ReadInt32()
	d.KokCostPct = b.ReadInt32()
	d.KokDurMs = b.ReadInt32()
	d.KokMaxStacks = b.ReadInt32()
	d.KokAnim = b.ReadInt32()
	d.MPCostPct = b.ReadInt32()
	d.VitalPct = b.ReadInt32()
	// consome exatamente o que foi escrito (mesmo acima do teto), guardando ≤ MaxComboSpells
	n := b.ReadInt32()
	for i := int32(0); i < n && i < 256; i++ {
		s := b.ReadInt32()
		if s > 0 && len(d.ComboSpells) < MaxComboSpells {
			d.ComboSpells = append(d.ComboSpells, s)
		}
	}
	d.ExecutePct = b.ReadInt32()
	d.IsPull = b.ReadByte()
	d.AuraSlowPct = b.ReadInt32()
	d.PullTiles = b.ReadInt32()
	d.DashTrail = b.ReadByte()
	d.DashTrailMs = b.ReadInt32()
	d.EarCost = b.ReadInt32()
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
// rebuildSpellIndexes: índices derivados do catálogo, consultados nos caminhos
// QUENTES (todo dano / todo acerto). Reconstruídos no boot e a cada save de
// spell — nunca varrer g.spellDefs dentro de combate.
func (g *Game) rebuildSpellIndexes() {
	red := make(map[int32]int32)
	ci := make(map[int32][]*SpellDef)
	for _, d := range g.spellDefs {
		if d == nil || d.Name == "" {
			continue
		}
		if d.Type == SpellTypeDomain && d.Map > 0 && d.DomainDmgReduce > red[d.Map] {
			red[d.Map] = d.DomainDmgReduce
		}
		if d.ComboOn != 0 {
			for _, s := range comboSpellList(d) {
				ci[s] = append(ci[s], d)
			}
		}
	}
	g.mapDmgReduce, g.comboIndex = red, ci
}

func (g *Game) saveSpell(d *SpellDef) {
	if d == nil || d.Num < 1 || d.Num > MaxSpells {
		return
	}
	defer g.rebuildSpellIndexes() // índices de combate seguem o catálogo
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

// learnSpell adiciona uma spell ao grimório do player (via item/quest/classe). Retorna false se já tem.
func (g *Game) learnSpell(p *Player, num int32) bool {
	if g.spellDefs[num] == nil {
		return false
	}
	for _, s := range p.spells {
		if s == num {
			return false
		}
	}
	p.spells = append(p.spells, num)
	p.send(g.spellsPacket(p))
	if p.autoAddSpellToHotbar(num) { // nova técnica inata cai no 1º slot livre do hotbar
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
		b.WriteInt32(g.spellCost(p, d))
		cd := d.CDTime
		if red := p.spellCooldownReduction(g, num); red > 0 {
			cd = cd * (100 - red) / 100
		}
		b.WriteInt32(cd)
		b.WriteByte(d.Type)
		b.WriteByte(d.RecastTele)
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

// explicitTarget resolve o alvo selecionado no cliente (C_TARGET): idx > 0 é
// player, idx < 0 é NPC no slot -idx. Validação NO USO (o índice pode estar
// velho): mesmo mapa, vivo, PvP permitido e dentro do alcance em QUALQUER
// direção (distância de Chebyshev — diagonais contam como 1).
func (g *Game) explicitTarget(p *Player, rng int32) (*MapNpc, *Player) {
	idx := p.targetIdx
	if idx > 0 {
		t := g.players[idx]
		if t != nil && t.mapNum == p.mapNum && t.hp > 0 &&
			g.canPvP(p, t) && chebDist(p.x, p.y, t.x, t.y) <= rng {
			return nil, t
		}
		return nil, nil
	}
	if idx < 0 {
		for _, n := range g.mapNpcs[p.mapNum] {
			if n.slot == -idx {
				if n.alive && n.owner != p && chebDist(p.x, p.y, n.x, n.y) <= rng {
					return n, nil
				}
				return nil, nil
			}
		}
	}
	return nil, nil
}

func chebDist(x1, y1, x2, y2 int32) int32 {
	return max32(abs32(x1-x2), abs32(y1-y2))
}

// healTarget: cura em ALIADO — com Alcance > 0 e um PLAYER marcado (C_TARGET)
// vivo, no mesmo mapa e dentro do alcance, a cura vai nele; senão, no próprio
// conjurador. Alcance 0 mantém o comportamento clássico (sempre em si; é o
// opt-in por spell — as curas antigas têm Range 0 e não mudam de alvo).
func (g *Game) healTarget(p *Player, def *SpellDef) *Player {
	if def.Range <= 0 || p.targetIdx <= 0 {
		return p
	}
	t := g.players[p.targetIdx]
	if t != nil && t != p && t.mapNum == p.mapNum && t.hp > 0 &&
		chebDist(p.x, p.y, t.x, t.y) <= def.Range {
		return t
	}
	return p
}

// dirFromTo: direção dominante de (fx,fy) até (tx,ty); fallback quando os
// pontos coincidem. Dá o sentido do empurrão "para fora" em área, respingo
// AoE e alvo marcado (p.dir pode apontar p/ outro lado).
func dirFromTo(fx, fy, tx, ty int32, fallback byte) byte {
	d1, _ := pullDirs(fx, fy, tx, ty)
	if d1 == dirNone {
		return fallback
	}
	return d1
}

// dirTowards: direção dominante do player até (tx,ty).
func (p *Player) dirTowards(tx, ty int32) byte {
	return dirFromTo(p.x, p.y, tx, ty, p.dir)
}

// spellSplash: respingo AoE ao redor do ponto de impacto (tx,ty) — metade do
// dano + mesmo status nos DEMAIS alvos no raio (spellNum 0: respingo não conta
// p/ combo/vida%/execução). O empurrão sai do ponto de impacto PARA FORA.
// Usado pelo dano instantâneo, pelo projétil (Reta) e pelo tipo Alvo.
func (g *Game) spellSplash(p *Player, def *SpellDef, mapNum, tx, ty int32, exceptN *MapNpc, exceptP *Player, power int32, knock byte) {
	if def.IsAoE == 0 || def.AoE <= 0 {
		return
	}
	for _, nn := range g.mapNpcs[mapNum] {
		if nn.alive && nn != exceptN && abs32(nn.x-tx)+abs32(nn.y-ty) <= def.AoE {
			g.spellHitNpc(p, mapNum, nn, 0, power/2, def.StunDuration, knock, dirFromTo(tx, ty, nn.x, nn.y, p.dir))
		}
	}
	// coleta os alvos ANTES de aplicar dano: matar um player o teletransporta
	// (warp muta mapPlayers), o que não pode acontecer durante o range.
	var splash []*Player
	for op := range g.mapPlayers[mapNum] {
		if op != exceptP && g.canPvP(p, op) && abs32(op.x-tx)+abs32(op.y-ty) <= def.AoE {
			splash = append(splash, op)
		}
	}
	for _, op := range splash {
		g.spellHitPlayer(p, op, 0, power/2, def.StunDuration, knock, dirFromTo(tx, ty, op.x, op.y, p.dir))
	}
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
	knock := knockOf(def)
	// empurrão em ÁREA sai do conjurador PARA FORA (por alvo) — com p.dir todo
	// mundo voava na direção encarada, mesmo quem estava atrás/do lado
	for _, n := range g.mapNpcs[p.mapNum] {
		if n.alive && area[[2]int32{n.x, n.y}] {
			g.spellHitNpc(p, p.mapNum, n, def.Num, power, def.StunDuration, knock, p.dirTowards(n.x, n.y))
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
		g.spellHitPlayer(p, op, def.Num, power, def.StunDuration, knock, p.dirTowards(op.x, op.y))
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
	// zona segura (Moral != 0): PvP e técnicas desativados. Por padrão os mapas
	// são zona segura; o admin marca "Zona perigosa" no editor de mapa p/ liberar.
	if m := g.world.GetMap(p.mapNum); m != nil && m.Moral != 0 {
		p.send(actionMsg("Zona segura: técnicas desativadas.", p.x, p.y, colCyan))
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
	if def.RequireInata > 0 && !g.canCastWithInata(p, now, def.RequireInata) {
		p.send(actionMsg("Você precisa estar com a técnica inata ativa para isso.", p.x, p.y, colCyan))
		return
	}
	// recast-teleporte (flag do editor): com o projétil em voo, recastar teleporta
	// até ele. Vale também no cast de teste (dev) — e ANTES do custo/CD, então o
	// recast continua grátis.
	if def.Type == SpellTypeReta && def.RecastTele != 0 && g.recastTeleportToProjectile(p, def) {
		return
	}
	// testMode (cast de dev p/ spell não aprendida) pula SÓ os requisitos de
	// level/aprendizado — custo de EA e cooldown valem SEMPRE (antes ele pulava
	// tudo e, como convidado-dev casta por esse caminho, parecia que o custo
	// "não funcionava")
	if !testMode && p.level < def.LevelReq {
		p.send(actionMsg("Nível "+strconv.Itoa(int(def.LevelReq))+" para "+def.Name+".", p.x, p.y, colRed))
		return
	}
	if p.spellCD != nil && now < p.spellCD[num] {
		p.send(actionMsg("Recarregando...", p.x, p.y, colWhite))
		return
	}
	// custo real: base + % da EA máx + consumo progressivo + buffs + kokusen
	cost := g.spellCost(p, def)
	if p.mp < cost {
		p.send(actionMsg("EA insuficiente.", p.x, p.y, colCyan))
		return
	}
	// custo em EAR (3º vital): checado ANTES de gastar qualquer um dos dois
	if def.EarCost > 0 && p.ear < def.EarCost {
		p.send(actionMsg("EAR insuficiente.", p.x, p.y, colWhite))
		return
	}
	// gasta MP/EAR e aplica cooldown
	p.mp -= cost
	p.lastCastCost = cost // refund devolve EXATAMENTE isto (a rampa muda o recálculo)
	if def.EarCost > 0 {
		p.ear -= def.EarCost
	}
	p.lastCastEarCost = def.EarCost
	p.noteRampCast(def) // consumo progressivo: próximo cast custa mais
	p.send(g.spellsPacket(p))
	if p.spellCD == nil {
		p.spellCD = make(map[int32]int64)
	}
	cd := def.CDTime
	if red := p.spellCooldownReduction(g, num); red > 0 {
		cd = cd * (100 - red) / 100
	}
	p.spellCD[num] = now + int64(cd)

	// cast time: mostra a anim de cast + balão (say) e adia a execução da magia
	if def.CastTime > 0 {
		p.casting = &PendingCast{spellNum: num, finishAtMs: now + int64(def.CastTime)}
		p.send(vitalsPacket(p)) // reflete o MP gasto na hora (ou mantém em modo teste)
		p.send(castBarPacket(def.CastTime, def.Name))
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
	if d.mapWide { // domínio de mapa: o dono está sempre dentro do próprio domínio
		return true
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

func (g *Game) canCastWithInata(p *Player, now int64, spellNum int32) bool {
	if spellNum <= 0 {
		return true
	}
	for _, b := range p.buffs {
		if b.spellNum == spellNum && now < b.until {
			return true
		}
	}
	def := g.spellDefs[spellNum]
	if def == nil || def.Type != SpellTypeInata || def.PetNum <= 0 || hasBuffFields(def) {
		return false
	}
	return p.dojutsu == def.PetNum && now < p.dojutsuUntil
}

func (g *Game) startSpellPersistVisual(p *Player, def *SpellDef) {
	if p == nil || def == nil || def.DomainAnim <= 0 {
		return
	}
	dur := def.DomainDur
	if dur <= 0 {
		dur = def.BuffDurMs
	}
	if dur <= 0 {
		dur = def.Duration
	}
	if dur <= 0 {
		dur = 10000
	}
	g.toMap(p.mapNum, spellPersistStartPacket(p, def, dur), nil)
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
	// dano/cura escala com o stat-base da spell: atributos (÷3), HP máx (÷10),
	// EA máx (÷10) ou refinamento (×1). Padrão = Inteligência.
	var base int32
	switch {
	case def.BaseStat >= 1 && def.BaseStat <= StatCount:
		base = p.getStat(int(def.BaseStat)-1) / 3
	case def.BaseStat == BaseStatMaxHP:
		base = p.maxHp / 10
	case def.BaseStat == BaseStatMaxEA:
		base = p.maxMp / 10
	case def.BaseStat == BaseStatRefine:
		base = p.refinePoints
	case def.BaseStat == BaseStatMaxEAR:
		base = p.maxEar / 10
	default:
		base = p.getStat(StatInt) / 3
	}
	power := def.Vital + base
	// domínio ativo amplifica o dano das OUTRAS magias do dono
	if p.domain != nil && p.domain.spellPct != 0 {
		power = power * (100 + p.domain.spellPct) / 100
	}
	// % de dano de buffs/debuffs de Técnica Inata (com sinal)
	if pct := p.buffDmgPct(); pct != 0 {
		power = power * (100 + pct) / 100
		if power < 1 {
			power = 1
		}
	}
	tx, ty := p.x, p.y
	var areaTiles []spellTile

	switch def.Type {
	case SpellTypeDomain:
		g.activateDomain(p, def)
	case SpellTypeSimpleD:
		g.castSimpleDomain(p, def)
	case SpellTypeHealHP:
		// cura em ALIADO: com Alcance > 0 e um player marcado, a cura vai nele
		t := g.healTarget(p, def)
		t.hp += power
		if t.hp > t.maxHp {
			t.hp = t.maxHp
		}
		g.toMap(t.mapNum, actionMsg("+"+strconv.Itoa(int(power)), t.x, t.y, colGreen), nil)
		if def.Duration > 0 { // HoT: cura ao longo do tempo (regeneração)
			g.applyHoT(t, def, max32(1, power/2))
		}
		if t != p {
			t.send(vitalsPacket(t))
			g.toMap(t.mapNum, playerVitalsPacket(t), t)
			tx, ty = t.x, t.y // anim da cura no aliado
		}
	case SpellTypeHealMP:
		t := g.healTarget(p, def)
		t.mp += power
		if t.mp > t.maxMp {
			t.mp = t.maxMp
		}
		g.toMap(t.mapNum, actionMsg("+"+strconv.Itoa(int(power))+" EA", t.x, t.y, colCyan), nil)
		if def.Duration > 0 {
			g.applyHoT(t, def, max32(1, power/2))
		}
		if t != p {
			t.send(vitalsPacket(t))
			g.toMap(t.mapNum, playerVitalsPacket(t), t)
			tx, ty = t.x, t.y
		}
	case SpellTypeHealEar:
		// mesmas regras das outras curas (aliado marcado com Alcance > 0, HoT)
		t := g.healTarget(p, def)
		t.ear += power
		if t.ear > t.maxEar {
			t.ear = t.maxEar
		}
		g.toMap(t.mapNum, actionMsg("+"+strconv.Itoa(int(power))+" EAR", t.x, t.y, colWhite), nil)
		if def.Duration > 0 {
			g.applyHoT(t, def, max32(1, power/2))
		}
		if t != p {
			t.send(vitalsPacket(t))
			g.toMap(t.mapNum, playerVitalsPacket(t), t)
			tx, ty = t.x, t.y
		}
	case SpellTypeWarp:
		if def.Map > 0 {
			g.warp(p, def.Map, int(def.X), int(def.Y))
		}
	case SpellTypeDash:
		// dano no caminho: com Vital > 0 o dash ATRAVESSA entidades, ferindo
		// cada uma cruzada; a SpellAnim vira RASTRO (toca em cada tile vacado);
		// "dano ao passar" (DashTrail) arma os tiles por DashTrailMs.
		dashMap := p.mapNum
		through := def.Vital > 0
		path := g.dashPath(p, def.Range, through)
		tx, ty = p.x, p.y
		if through {
			g.dashDamagePath(p, dashMap, def, path, power)
		}
		if def.SpellAnim > 0 {
			for _, t := range path {
				g.toMap(dashMap, spellCastPacket(int32(p.index), num, t.x, t.y, def.Type, def.SpellAnim, 0), nil)
			}
		}
		if def.DashTrail != 0 {
			g.addDashTrail(p, dashMap, def, path, power)
		}
	case SpellTypeReta:
		// projétil que viaja em linha reta; o dano é resolvido quando ele acerta
		// (ver projectile.go). O visual fica por conta dos pacotes do projétil.
		g.spawnProjectile(p, def, power)
	case SpellTypeArea:
		areaTiles, tx, ty = g.areaSpellTiles(p, def)
		g.applyAreaSpell(p, def, areaTiles, power)
	case SpellTypeScript:
		// técnica inata de script: dispara o efeito Go registrado (DomainScript = nº)
		g.runScript(p, def.DomainScript, def.Num)
	case SpellTypePet:
		g.activateSummon(p, def.PetNum, false)
		tx, ty = p.x, p.y
	case SpellTypeTrans:
		// transformação definida NA PRÓPRIA spell (sprite/buffs); PetNum > 0 sem
		// campos próprios mantém o caminho legado do catálogo de transformações.
		if def.TransSprite > 0 || hasBuffFields(def) {
			g.castTransSpell(p, def)
		} else {
			g.activateTransform(p, def.PetNum, false)
		}
		tx, ty = p.x, p.y
	case SpellTypeInata:
		// Técnica Inata: buff em si / debuff no inimigo definidos na spell
		// (Sprite preenchido também conta: buff/maldição que troca a sprite);
		// PetNum > 0 sem campos próprios mantém o dojutsu legado.
		castOK := true
		if hasBuffFields(def) || def.TransSprite > 0 {
			castOK = g.castBuffSpell(p, def)
		} else {
			g.activateDojutsu(p, def.PetNum, false)
		}
		if castOK {
			g.startSpellPersistVisual(p, def)
		}
		tx, ty = p.x, p.y
	case SpellTypeKokusen:
		// dano normal à frente + rolagem da chance 1/N do acerto verdadeiro
		rng := def.Range
		if rng < 1 {
			rng = 1
		}
		n, victim, ex, ey := g.spellTargetAny(p, rng)
		tx, ty = ex, ey
		if n != nil {
			g.spellHitNpc(p, p.mapNum, n, num, power, def.StunDuration, knockOf(def), p.dir)
		} else if victim != nil {
			g.spellHitPlayer(p, victim, num, power, def.StunDuration, knockOf(def), p.dir)
		}
		g.rollKokusen(p, def)
	case SpellTypeTarget:
		// Alvo: acerta o alvo SELECIONADO (clique no jogador/NPC) em qualquer
		// direção dentro do Alcance. Sem alvo válido a técnica nem executa:
		// devolve o custo (o CD fica, como nos outros refunds).
		rng := def.Range
		if rng < 1 {
			rng = 1
		}
		n, victim := g.explicitTarget(p, rng)
		knock := knockOf(def)
		if n != nil {
			tx, ty = n.x, n.y
			g.spellHitNpc(p, p.mapNum, n, num, power, def.StunDuration, knock, p.dirTowards(tx, ty))
			if def.Duration > 0 && n.alive { // DoT no alvo (veneno/queimadura)
				g.applyDoTNpc(p, p.mapNum, n, def, max32(1, power/2))
			}
		} else if victim != nil {
			tx, ty = victim.x, victim.y
			g.spellHitPlayer(p, victim, num, power, def.StunDuration, knock, p.dirTowards(tx, ty))
			if def.Duration > 0 && g.players[victim.index] == victim && victim.hp > 0 {
				g.applyDoTPlayer(p, victim, def, max32(1, power/2))
			}
		} else {
			g.refundSpellCost(p, def)
			p.send(actionMsg("Sem alvo válido (clique num alvo).", p.x, p.y, colWhite))
			return
		}
		// AoE: respinga ao redor do alvo marcado (mesma regra do dano instantâneo)
		g.spellSplash(p, def, p.mapNum, tx, ty, n, victim, power, knock)
	default: // DamageHP / DamageMP: dano instantâneo em NPC OU player (PvP)
		rng := def.Range
		if rng < 1 {
			rng = 1
		}
		n, victim, ex, ey := g.spellTargetAny(p, rng)
		tx, ty = ex, ey
		knock := knockOf(def)
		if n != nil {
			g.spellHitNpc(p, p.mapNum, n, num, power, def.StunDuration, knock, p.dir)
			if def.Duration > 0 && n.alive { // DoT no alvo (veneno/queimadura)
				g.applyDoTNpc(p, p.mapNum, n, def, max32(1, power/2))
			}
		} else if victim != nil {
			g.spellHitPlayer(p, victim, num, power, def.StunDuration, knock, p.dir)
			if def.Duration > 0 && g.players[victim.index] == victim && victim.hp > 0 {
				g.applyDoTPlayer(p, victim, def, max32(1, power/2))
			}
		}
		// AoE: respinga (metade do dano + mesmo status) ao redor do ponto de impacto
		g.spellSplash(p, def, p.mapNum, tx, ty, n, victim, power, knock)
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

// castBarPacket: barra de progresso do cast p/ o PRÓPRIO conjurador.
func castBarPacket(durMs int32, name string) []byte {
	b := NewBuffer()
	b.WriteInt32(S_CAST_BAR)
	b.WriteInt32(durMs)
	b.WriteString(name)
	return frame(b)
}

func sayBubblePacket(idx int32, text string, durMs int32) []byte {
	b := NewBuffer()
	b.WriteInt32(S_SAY)
	b.WriteInt32(idx)
	b.WriteString(text)
	b.WriteInt32(durMs)
	return frame(b)
}
