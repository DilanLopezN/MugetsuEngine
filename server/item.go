package main

// Itens: definições (ItemDef = porta do ItemRec do modTypes.bas), persistidas no
// DB e editáveis pelo Item editor. Ainda sem inventário/drop — esta é a fundação
// (catálogo + editor), próximo passo do roadmap (M3).

// ItemDef espelha o ItemRec do VB6 (subconjunto pragmático, mas com round-trip
// completo p/ o editor não perder campos).
type ItemDef struct {
	Num          int32   `json:"num"`
	Name         string  `json:"name"`
	Desc         string  `json:"desc"`
	Sound        string  `json:"sound"`
	Pic          int32   `json:"pic"`
	Type         byte    `json:"type"`
	Data1        int32   `json:"data1"`
	Data2        int32   `json:"data2"`
	Data3        int32   `json:"data3"`
	ClassReq     int32   `json:"classReq"`
	AccessReq    int32   `json:"accessReq"`
	LevelReq     int32   `json:"levelReq"`
	Price        int32   `json:"price"`
	AddStat      [5]byte `json:"addStat"` // Str/End/Int/Agi/Will
	StatReq      [5]byte `json:"statReq"`
	Rarity       byte    `json:"rarity"`
	Speed        int32   `json:"speed"`
	Handed       int32   `json:"handed"`
	BindType     byte    `json:"bindType"`
	Animation    int32   `json:"animation"`
	Paperdoll    int32   `json:"paperdoll"`
	AddHP        int32   `json:"addHp"`
	AddMP        int32   `json:"addMp"`
	AddEXP       int32   `json:"addExp"`
	CastSpell    int32   `json:"castSpell"`
	InstaCast    byte    `json:"instaCast"`
	StunDuration int32   `json:"stunDuration"`
}

const MaxItems = 255

// tipos de item (ITEM_TYPE_* do modConstants)
const (
	ItemTypeNone     = 0
	ItemTypeWeapon   = 1
	ItemTypeArmor    = 2
	ItemTypeHelmet   = 3
	ItemTypeShield   = 4
	ItemTypeConsume  = 5
	ItemTypeKey      = 6
	ItemTypeCurrency = 7
	ItemTypeSpell    = 8
	ItemTypeScript   = 9
)

// catálogo padrão (semeia o DB na 1ª vez)
func defaultItemDefs() map[int32]*ItemDef {
	return map[int32]*ItemDef{
		// Armas (Data1 = dano base)
		1: {Num: 1, Name: "Kunai", Desc: "Arma básica ninja. Dano +5.", Pic: 1, Type: ItemTypeWeapon, Data1: 5, Price: 10, LevelReq: 1, AddStat: [5]byte{2, 0, 0, 1, 0}},
		2: {Num: 2, Name: "Poção de Vida", Desc: "Recupera 50 de HP.", Pic: 2, Type: ItemTypeConsume, AddHP: 50, Price: 25},
		3: {Num: 3, Name: "Ryo", Desc: "Moeda do mundo ninja.", Pic: 3, Type: ItemTypeCurrency, Price: 1},
		// Armaduras
		4: {Num: 4, Name: "Colete Ninja", Desc: "Colete leve. Def +5.", Pic: 4, Type: ItemTypeArmor, Data2: 5, Price: 30, LevelReq: 3, AddStat: [5]byte{0, 2, 0, 0, 1}, Paperdoll: 1},
		// Capacetes
		5: {Num: 5, Name: "Bandana de Ferro", Desc: "Bandana reforçada. Def +3.", Pic: 5, Type: ItemTypeHelmet, Data2: 3, Price: 20, LevelReq: 2, AddStat: [5]byte{0, 1, 0, 0, 0}},
		// Escudos (pouco usados em Naruto, mas mantemos o sistema)
		6: {Num: 6, Name: "Protetor de Braço", Desc: "Protetor de braço. Def +4.", Pic: 6, Type: ItemTypeShield, Data2: 4, Price: 25, LevelReq: 2, AddStat: [5]byte{0, 2, 0, 0, 0}},
		// Consumíveis extras
		7: {Num: 7, Name: "Poção de EA", Desc: "Recupera 30 de Energia Amaldiçoada.", Pic: 7, Type: ItemTypeConsume, AddMP: 30, Price: 20},
		8: {Num: 8, Name: "Pílula Ninja", Desc: "Aumenta EXP em 30.", Pic: 8, Type: ItemTypeConsume, AddEXP: 30, Price: 15},
		// Coleta & craft
		9:  {Num: 9, Name: "Madeira", Desc: "Tronco coletado de árvores. Matéria-prima.", Pic: 3, Type: ItemTypeNone, Price: 2},
		10: {Num: 10, Name: "Machado", Desc: "Ferramenta de corte. Necessária p/ derrubar árvores. Dano +3.", Pic: 1, Type: ItemTypeWeapon, Data1: 3, Price: 40, LevelReq: 1},
		11: {Num: 11, Name: "Tábua", Desc: "Madeira beneficiada. Usada em construções.", Pic: 3, Type: ItemTypeNone, Price: 6},
	}
}

// (de)serialização — MESMA ordem do cliente (itemeditor.lua).
func writeItemDef(b *Buffer, d *ItemDef) {
	b.WriteInt32(d.Num)
	b.WriteString(d.Name)
	b.WriteString(d.Desc)
	b.WriteString(d.Sound)
	b.WriteInt32(d.Pic)
	b.WriteByte(d.Type)
	b.WriteInt32(d.Data1)
	b.WriteInt32(d.Data2)
	b.WriteInt32(d.Data3)
	b.WriteInt32(d.ClassReq)
	b.WriteInt32(d.AccessReq)
	b.WriteInt32(d.LevelReq)
	b.WriteInt32(d.Price)
	for i := 0; i < 5; i++ {
		b.WriteByte(d.AddStat[i])
	}
	for i := 0; i < 5; i++ {
		b.WriteByte(d.StatReq[i])
	}
	b.WriteByte(d.Rarity)
	b.WriteInt32(d.Speed)
	b.WriteInt32(d.Handed)
	b.WriteByte(d.BindType)
	b.WriteInt32(d.Animation)
	b.WriteInt32(d.Paperdoll)
	b.WriteInt32(d.AddHP)
	b.WriteInt32(d.AddMP)
	b.WriteInt32(d.AddEXP)
	b.WriteInt32(d.CastSpell)
	b.WriteByte(d.InstaCast)
	b.WriteInt32(d.StunDuration)
}

func readItemDef(b *Buffer) *ItemDef {
	d := &ItemDef{}
	d.Num = b.ReadInt32()
	d.Name = b.ReadString()
	d.Desc = b.ReadString()
	d.Sound = b.ReadString()
	d.Pic = b.ReadInt32()
	d.Type = b.ReadByte()
	d.Data1 = b.ReadInt32()
	d.Data2 = b.ReadInt32()
	d.Data3 = b.ReadInt32()
	d.ClassReq = b.ReadInt32()
	d.AccessReq = b.ReadInt32()
	d.LevelReq = b.ReadInt32()
	d.Price = b.ReadInt32()
	for i := 0; i < 5; i++ {
		d.AddStat[i] = b.ReadByte()
	}
	for i := 0; i < 5; i++ {
		d.StatReq[i] = b.ReadByte()
	}
	d.Rarity = b.ReadByte()
	d.Speed = b.ReadInt32()
	d.Handed = b.ReadInt32()
	d.BindType = b.ReadByte()
	d.Animation = b.ReadInt32()
	d.Paperdoll = b.ReadInt32()
	d.AddHP = b.ReadInt32()
	d.AddMP = b.ReadInt32()
	d.AddEXP = b.ReadInt32()
	d.CastSpell = b.ReadInt32()
	d.InstaCast = b.ReadByte()
	d.StunDuration = b.ReadInt32()
	return d
}

// catálogo completo p/ o editor (1..MaxItems, em ordem)
func (g *Game) itemDefsPacket() []byte {
	b := NewBuffer()
	b.WriteInt32(S_ITEM_DEFS)
	b.WriteInt32(MaxItems)
	for i := int32(1); i <= MaxItems; i++ {
		d := g.itemDefs[i]
		if d == nil {
			d = &ItemDef{Num: i}
		}
		writeItemDef(b, d)
	}
	return frame(b)
}
