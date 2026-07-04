package main

// Classes jogáveis 100% configuráveis (porta do ClassRec do VB6, editável in-game).
// Cada classe define: stats iniciais, pontos livres, sprites por sexo (lista
// escolhível na criação), itens iniciais e técnicas inatas iniciais. Persistida no DB.

const (
	MaxClasses        = 50
	maxClassListField = 256 // teto defensivo p/ contagens lidas da rede
)

type ClassStartItem struct {
	Item  int32 `json:"item"`
	Value int32 `json:"value"`
}

type ClassSpellUnlock struct {
	Spell int32 `json:"spell"`
	Level int32 `json:"level"`
}

type ClassDef struct {
	Num           int32              `json:"num"`
	Name          string             `json:"name"`
	Desc          string             `json:"desc"`
	Locked        byte               `json:"locked"` // 1 = não selecionável na criação
	Stats         [5]int32           `json:"stats"`  // Str/End/Int/Agi/Will iniciais
	StartPoints   int32              `json:"startPoints"`
	MaleSprites   []int32            `json:"maleSprites"`   // sprites escolhíveis (masculino)
	FemaleSprites []int32            `json:"femaleSprites"` // sprites escolhíveis (feminino)
	StartItems    []ClassStartItem   `json:"startItems"`
	StartSpells   []int32            `json:"startSpells,omitempty"` // legado: tratado como level 1
	SpellUnlocks  []ClassSpellUnlock `json:"spellUnlocks,omitempty"`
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
	normalizeClassDef(d)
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
	b.WriteInt32(int32(len(d.SpellUnlocks)))
	for _, sp := range d.SpellUnlocks {
		b.WriteInt32(sp.Spell)
		b.WriteInt32(sp.Level)
	}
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
	if b.Remaining() >= 4 {
		n = clampCount(b.ReadInt32())
		for i := int32(0); i < n; i++ {
			d.SpellUnlocks = append(d.SpellUnlocks, ClassSpellUnlock{Spell: b.ReadInt32(), Level: b.ReadInt32()})
		}
	}
	normalizeClassDef(d)
	return d
}

func normalizeClassDef(d *ClassDef) {
	if d == nil {
		return
	}
	if len(d.SpellUnlocks) == 0 && len(d.StartSpells) > 0 {
		for _, s := range d.StartSpells {
			if s > 0 {
				d.SpellUnlocks = append(d.SpellUnlocks, ClassSpellUnlock{Spell: s, Level: 1})
			}
		}
	}
	d.StartSpells = d.StartSpells[:0]
	seen := make(map[int32]bool, len(d.SpellUnlocks))
	out := d.SpellUnlocks[:0]
	for _, sp := range d.SpellUnlocks {
		if sp.Spell <= 0 || seen[sp.Spell] {
			continue
		}
		if sp.Level < 1 {
			sp.Level = 1
		}
		seen[sp.Spell] = true
		out = append(out, sp)
		d.StartSpells = append(d.StartSpells, sp.Spell)
	}
	d.SpellUnlocks = out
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
	normalizeClassDef(d)
	g.classDefs[d.Num] = d
	_ = g.store.SaveClass(d.Num, d)
}

// applyClass preenche o Character novo com a config da classe: stats, pontos,
// sprite validado por sexo, itens e técnicas inatas iniciais. Roda na criação (addChar).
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
	// técnicas inatas iniciais (só as que existem)
	ch.Spells = nil
	level := ch.Level
	if level < 1 {
		level = 1
	}
	normalizeClassDef(def)
	for _, sp := range def.SpellUnlocks {
		if sp.Level <= level && sp.Spell > 0 && g.spellDefs[sp.Spell] != nil {
			ch.Spells = append(ch.Spells, sp.Spell)
		}
	}
}

func (g *Game) unlockClassSpells(p *Player, notify bool) {
	if p == nil || p.account == nil || p.account.Char == nil {
		return
	}
	def := g.classDefs[p.account.Char.Class]
	if def == nil {
		return
	}
	normalizeClassDef(def)
	for _, sp := range def.SpellUnlocks {
		if sp.Level > p.level || g.spellDefs[sp.Spell] == nil || p.hasSpell(sp.Spell) {
			continue
		}
		if notify {
			if g.learnSpell(p, sp.Spell) {
				if d := g.spellDefs[sp.Spell]; d != nil && d.Name != "" {
					p.send(actionMsgKind("Técnica inata desbloqueada: "+d.Name, p.x, p.y, colCyan, ActionMsgScreen))
				}
			}
			continue
		}
		p.spells = append(p.spells, sp.Spell)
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

// catálogo padrão (semeado na 1ª vez; porta as 3 classes base com config real)
func defaultClassDefs() map[int32]*ClassDef {
	return map[int32]*ClassDef{
		1: {
			Num: 1, Name: "Corpo a Corpo", Desc: "Especialista em combate corpo-a-corpo. Força e agilidade.",
			Stats: [5]int32{4, 3, 1, 3, 1}, StartPoints: 0,
			MaleSprites: []int32{1, 2, 3, 4}, FemaleSprites: []int32{1, 2, 3, 4},
			StartItems:   []ClassStartItem{{Item: 1, Value: 1}, {Item: 2, Value: 3}}, // Kunai + 3 Poções
			SpellUnlocks: []ClassSpellUnlock{},
		},
		2: {
			Num: 2, Name: "Técnica Inata", Desc: "Mestre das técnicas inatas elementais. Inteligência e EA.",
			Stats: [5]int32{1, 2, 4, 1, 3}, StartPoints: 0,
			MaleSprites: []int32{1, 2, 3, 4}, FemaleSprites: []int32{1, 2, 3, 4},
			StartItems:   []ClassStartItem{{Item: 7, Value: 3}},    // 3 Poções de Chakra
			SpellUnlocks: []ClassSpellUnlock{{Spell: 1, Level: 1}}, // Bola de Fogo
		},
		3: {
			Num: 3, Name: "Controle Mental", Desc: "Ilusionista. Controle mental, vontade e EA.",
			Stats: [5]int32{1, 2, 3, 1, 4}, StartPoints: 0,
			MaleSprites: []int32{1, 2, 3, 4}, FemaleSprites: []int32{1, 2, 3, 4},
			StartItems:   []ClassStartItem{{Item: 7, Value: 2}},
			SpellUnlocks: []ClassSpellUnlock{{Spell: 4, Level: 1}}, // Drenar Chakra
		},
	}
}
