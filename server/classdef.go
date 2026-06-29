package main

// Classes jogáveis 100% configuráveis (porta do ClassRec do VB6, editável in-game).
// Cada classe define: stats iniciais, pontos livres, sprites por sexo (lista
// escolhível na criação), itens iniciais e jutsus iniciais. Persistida no DB.

const (
	MaxClasses        = 50
	maxClassListField = 256 // teto defensivo p/ contagens lidas da rede
)

type ClassStartItem struct {
	Item  int32 `json:"item"`
	Value int32 `json:"value"`
}

type ClassDef struct {
	Num           int32            `json:"num"`
	Name          string           `json:"name"`
	Desc          string           `json:"desc"`
	Locked        byte             `json:"locked"` // 1 = não selecionável na criação
	Stats         [5]int32         `json:"stats"`  // Str/End/Int/Agi/Will iniciais
	StartPoints   int32            `json:"startPoints"`
	MaleSprites   []int32          `json:"maleSprites"`   // sprites escolhíveis (masculino)
	FemaleSprites []int32          `json:"femaleSprites"` // sprites escolhíveis (feminino)
	StartItems    []ClassStartItem `json:"startItems"`
	StartSpells   []int32          `json:"startSpells"`
}

// sprites permitidos p/ um sexo (0=M, 1=F). Fallback: se a lista estiver vazia,
// nil (o chamador decide aceitar qualquer sprite).
func (d *ClassDef) spritesFor(sex byte) []int32 {
	if sex == SEX_FEMALE {
		return d.FemaleSprites
	}
	return d.MaleSprites
}

const (
	SEX_MALE   = 0
	SEX_FEMALE = 1
)

func writeClassDef(b *Buffer, d *ClassDef) {
	b.WriteInt32(d.Num)
	b.WriteString(d.Name)
	b.WriteString(d.Desc)
	b.WriteByte(d.Locked)
	for i := 0; i < 5; i++ {
		b.WriteInt32(d.Stats[i])
	}
	b.WriteInt32(d.StartPoints)
	writeInt32List(b, d.MaleSprites)
	writeInt32List(b, d.FemaleSprites)
	b.WriteInt32(int32(len(d.StartItems)))
	for _, it := range d.StartItems {
		b.WriteInt32(it.Item)
		b.WriteInt32(it.Value)
	}
	writeInt32List(b, d.StartSpells)
}

func readClassDef(b *Buffer) *ClassDef {
	d := &ClassDef{}
	d.Num = b.ReadInt32()
	d.Name = b.ReadString()
	d.Desc = b.ReadString()
	d.Locked = b.ReadByte()
	for i := 0; i < 5; i++ {
		d.Stats[i] = b.ReadInt32()
	}
	d.StartPoints = b.ReadInt32()
	d.MaleSprites = readInt32List(b)
	d.FemaleSprites = readInt32List(b)
	n := clampCount(b.ReadInt32())
	for i := int32(0); i < n; i++ {
		d.StartItems = append(d.StartItems, ClassStartItem{Item: b.ReadInt32(), Value: b.ReadInt32()})
	}
	d.StartSpells = readInt32List(b)
	return d
}

func writeInt32List(b *Buffer, list []int32) {
	b.WriteInt32(int32(len(list)))
	for _, v := range list {
		b.WriteInt32(v)
	}
}

func readInt32List(b *Buffer) []int32 {
	n := clampCount(b.ReadInt32())
	if n == 0 {
		return nil
	}
	out := make([]int32, 0, n)
	for i := int32(0); i < n; i++ {
		out = append(out, b.ReadInt32())
	}
	return out
}

func clampCount(n int32) int32 {
	if n < 0 {
		return 0
	}
	if n > maxClassListField {
		return maxClassListField
	}
	return n
}

// ---- métodos de jogo ----

// classDefsPacket = catálogo COMPLETO (todos os slots) p/ o editor.
func (g *Game) classDefsPacket() []byte {
	b := NewBuffer()
	b.WriteInt32(S_CLASS_DEFS)
	b.WriteInt32(MaxClasses)
	for i := int32(1); i <= MaxClasses; i++ {
		d := g.classDefs[i]
		if d == nil {
			d = &ClassDef{Num: i}
		}
		writeClassDef(b, d)
	}
	return frame(b)
}

// newCharPacket = só as classes VÁLIDAS (com nome, não-locked) p/ a tela de criação.
func (g *Game) newCharPacket() []byte {
	var valid []*ClassDef
	for i := int32(1); i <= MaxClasses; i++ {
		if d := g.classDefs[i]; d != nil && d.Name != "" && d.Locked == 0 {
			valid = append(valid, d)
		}
	}
	b := NewBuffer()
	b.WriteInt32(S_NEW_CHAR)
	b.WriteInt32(int32(len(valid)))
	for _, d := range valid {
		writeClassDef(b, d)
	}
	return frame(b)
}

func (g *Game) saveClass(d *ClassDef) {
	if d == nil || d.Num < 1 || d.Num > MaxClasses {
		return
	}
	g.classDefs[d.Num] = d
	_ = g.store.SaveClass(d.Num, d)
}

// applyClass preenche o Character novo com a config da classe: stats, pontos,
// sprite validado por sexo, itens e jutsus iniciais. Roda na criação (addChar).
func (g *Game) applyClass(ch *Character, def *ClassDef, sex byte, sprite int32) {
	// stats (cada um >= 1)
	for i := 0; i < 5; i++ {
		s := def.Stats[i]
		if s < 1 {
			s = 1
		}
		ch.Stats[i] = s
	}
	ch.Points = def.StartPoints
	// sprite: precisa estar na lista da classe p/ o sexo (se houver lista)
	ch.Sprite = g.validClassSprite(def, sex, sprite)
	// itens iniciais (cada um num slot)
	ch.Inventory = nil
	for _, it := range def.StartItems {
		if it.Item > 0 && g.itemDefs[it.Item] != nil {
			v := it.Value
			if v < 1 {
				v = 1
			}
			ch.Inventory = append(ch.Inventory, InvSlot{Num: it.Item, Value: v})
		}
	}
	// jutsus iniciais (só os que existem)
	ch.Spells = nil
	for _, s := range def.StartSpells {
		if s > 0 && g.spellDefs[s] != nil {
			ch.Spells = append(ch.Spells, s)
		}
	}
}

// validClassSprite devolve um sprite permitido p/ a classe+sexo. Se o pedido não
// está na lista, usa o 1º da lista; se a classe não tem lista, aceita o pedido.
func (g *Game) validClassSprite(def *ClassDef, sex byte, want int32) int32 {
	list := def.spritesFor(sex)
	if len(list) == 0 {
		if want < 1 {
			return 1
		}
		return want
	}
	for _, s := range list {
		if s == want {
			return want
		}
	}
	return list[0]
}

// firstValidClass = nº da 1ª classe selecionável (fallback de criação).
func (g *Game) firstValidClass() int32 {
	for i := int32(1); i <= MaxClasses; i++ {
		if d := g.classDefs[i]; d != nil && d.Name != "" && d.Locked == 0 {
			return i
		}
	}
	return 1
}

// catálogo padrão (semeado na 1ª vez; porta as 3 classes antigas com config real)
func defaultClassDefs() map[int32]*ClassDef {
	return map[int32]*ClassDef{
		1: {
			Num: 1, Name: "Taijutsu", Desc: "Especialista em combate corpo-a-corpo. Força e agilidade.",
			Stats: [5]int32{4, 3, 1, 3, 1}, StartPoints: 0,
			MaleSprites: []int32{1, 2, 3, 4}, FemaleSprites: []int32{1, 2, 3, 4},
			StartItems:  []ClassStartItem{{Item: 1, Value: 1}, {Item: 2, Value: 3}}, // Kunai + 3 Poções
			StartSpells: []int32{},
		},
		2: {
			Num: 2, Name: "Ninjutsu", Desc: "Mestre dos jutsus elementais. Inteligência e chakra.",
			Stats: [5]int32{1, 2, 4, 1, 3}, StartPoints: 0,
			MaleSprites: []int32{1, 2, 3, 4}, FemaleSprites: []int32{1, 2, 3, 4},
			StartItems:  []ClassStartItem{{Item: 7, Value: 3}}, // 3 Poções de Chakra
			StartSpells: []int32{1},                            // Bola de Fogo
		},
		3: {
			Num: 3, Name: "Genjutsu", Desc: "Ilusionista. Controle mental, vontade e chakra.",
			Stats: [5]int32{1, 2, 3, 1, 4}, StartPoints: 0,
			MaleSprites: []int32{1, 2, 3, 4}, FemaleSprites: []int32{1, 2, 3, 4},
			StartItems:  []ClassStartItem{{Item: 7, Value: 2}},
			StartSpells: []int32{4}, // Drenar Chakra
		},
	}
}
