package main

// Clãs jogáveis (substituem o antigo conceito de "vila"). Cada clã define um
// bônus de atributos iniciais, técnicas de clã concedidas na criação e o ponto
// de spawn/respawn dos seus membros. O id do clã é guardado no byte Character.Vila
// (reaproveitado) — por isso a criação, o ranking e a ficha continuam usando esse
// campo, só que agora ele referencia uma ClanDef editável em vez de uma vila fixa.

const MaxClans = 50

type ClanDef struct {
	Num      int32    `json:"num"`
	Name     string   `json:"name"`
	Desc     string   `json:"desc"`
	Stats    [5]int32 `json:"stats"`            // bônus somado aos stats da classe (Str/End/Int/Agi/Will)
	Spells   []int32  `json:"spells,omitempty"` // técnicas de clã concedidas na criação
	StartMap int32    `json:"startMap"`         // mapa de spawn/respawn (0 = usa o ponto global)
	StartX   int32    `json:"startX"`
	StartY   int32    `json:"startY"`
}

func writeClanDef(b *Buffer, d *ClanDef) {
	b.WriteInt32(d.Num)
	b.WriteString(d.Name)
	b.WriteString(d.Desc)
	for i := 0; i < 5; i++ {
		b.WriteInt32(d.Stats[i])
	}
	writeInt32List(b, d.Spells)
	b.WriteInt32(d.StartMap)
	b.WriteInt32(d.StartX)
	b.WriteInt32(d.StartY)
}

func readClanDef(b *Buffer) *ClanDef {
	d := &ClanDef{}
	d.Num = b.ReadInt32()
	d.Name = b.ReadString()
	d.Desc = b.ReadString()
	for i := 0; i < 5; i++ {
		d.Stats[i] = b.ReadInt32()
	}
	d.Spells = readInt32List(b)
	d.StartMap = b.ReadInt32()
	d.StartX = b.ReadInt32()
	d.StartY = b.ReadInt32()
	return d
}

// clanDefsPacket = catálogo COMPLETO (todos os slots) p/ o editor e a criação.
func (g *Game) clanDefsPacket() []byte {
	b := NewBuffer()
	b.WriteInt32(S_CLAN_DEFS)
	b.WriteInt32(MaxClans)
	for i := int32(1); i <= MaxClans; i++ {
		d := g.clanDefs[i]
		if d == nil {
			d = &ClanDef{Num: i}
		}
		writeClanDef(b, d)
	}
	return frame(b)
}

func (g *Game) saveClan(d *ClanDef) {
	if d == nil || d.Num < 1 || d.Num > MaxClans {
		return
	}
	g.clanDefs[d.Num] = d
	_ = g.store.SaveClan(d.Num, d)
}

// clanSpawn devolve o ponto de spawn/respawn do clã (id no byte vila). Se o clã
// não define um mapa válido, cai no ponto inicial global.
func (g *Game) clanSpawn(clan byte) (int32, int32, int32) {
	if d := g.clanDefs[int32(clan)]; d != nil && d.StartMap >= 1 {
		return d.StartMap, d.StartX, d.StartY
	}
	return StartMap, StartX, StartY
}

// applyClan soma os bônus do clã aos stats já definidos pela classe e concede as
// técnicas de clã. Também posiciona o novo personagem no spawn do clã. Roda na
// criação (addChar), DEPOIS de applyClass.
func (g *Game) applyClan(ch *Character, clan byte) {
	d := g.clanDefs[int32(clan)]
	if d == nil {
		return
	}
	for i := 0; i < 5; i++ {
		ch.Stats[i] += d.Stats[i]
		if ch.Stats[i] < 1 {
			ch.Stats[i] = 1
		}
	}
	for _, s := range d.Spells {
		if s <= 0 || g.spellDefs[s] == nil {
			continue
		}
		dup := false
		for _, have := range ch.Spells {
			if have == s {
				dup = true
				break
			}
		}
		if !dup {
			ch.Spells = append(ch.Spells, s)
		}
	}
	if d.StartMap >= 1 {
		ch.Map, ch.X, ch.Y = d.StartMap, d.StartX, d.StartY
	}
}

// clanName é usado só em logs/servidor; o cliente resolve o nome pelo catálogo.
func (g *Game) clanName(clan byte) string {
	if d := g.clanDefs[int32(clan)]; d != nil && d.Name != "" {
		return d.Name
	}
	return "Sem clã"
}

// catálogo padrão: os principais clãs de Jujutsu Kaisen (semeado na 1ª vez).
// Nascem todos no mapa 1 em tiles distintos (como as antigas vilas); o admin
// ajusta stats/técnicas/spawn no editor de Clã. Spells ficam vazias por padrão
// pois dependem do catálogo de técnicas do servidor.
func defaultClanDefs() map[int32]*ClanDef {
	return map[int32]*ClanDef{
		1: {Num: 1, Name: "Clã Gojo", Desc: "Linhagem dos Seis Olhos e do Limitless. Enorme reserva de energia amaldiçoada.",
			Stats: [5]int32{0, 1, 3, 1, 1}, StartMap: 1, StartX: 5, StartY: 5},
		2: {Num: 2, Name: "Clã Zen'in", Desc: "Um dos três grandes clãs. Tradição guerreira e técnicas herdadas (Dez Sombras, Projeção).",
			Stats: [5]int32{3, 2, 0, 1, 0}, StartMap: 1, StartX: 9, StartY: 5},
		3: {Num: 3, Name: "Clã Kamo", Desc: "Um dos três grandes clãs. Mestres da Manipulação de Sangue.",
			Stats: [5]int32{1, 1, 2, 0, 2}, StartMap: 1, StartX: 13, StartY: 5},
		4: {Num: 4, Name: "Clã Inumaki", Desc: "Portadores da Fala Amaldiçoada — cada palavra carrega energia amaldiçoada.",
			Stats: [5]int32{0, 1, 1, 0, 4}, StartMap: 1, StartX: 17, StartY: 5},
		5: {Num: 5, Name: "Clã Fushiguro", Desc: "Ramo ligado à técnica das Dez Sombras. Invocações e agilidade.",
			Stats: [5]int32{1, 1, 1, 3, 0}, StartMap: 1, StartX: 21, StartY: 5},
	}
}
