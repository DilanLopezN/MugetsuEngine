package main

// Craft (fabricação): receitas que transformam itens (ingredientes) em um item
// de saída. Editável pelo editor de craft; o player abre a janela de craft, vê
// as receitas e fabrica se tiver os materiais. Servidor é autoritativo (checa e
// consome os ingredientes, entrega o resultado).

import "strconv"

const (
	MaxCrafts        = 100
	CraftIngredients = 4 // ingredientes por receita
)

type CraftIngredient struct {
	Item   int32 `json:"item"`
	Amount int32 `json:"amount"`
}

type CraftDef struct {
	Num         int32                             `json:"num"`
	Name        string                            `json:"name"`
	OutItem     int32                             `json:"outItem"`
	OutAmount   int32                             `json:"outAmount"`
	LevelReq    int32                             `json:"levelReq"`
	Ingredients [CraftIngredients]CraftIngredient `json:"ingredients"`
}

func defaultCraftDefs() map[int32]*CraftDef {
	return map[int32]*CraftDef{
		// Tábua: 2 Madeira (9) -> 1 Tábua (11).
		1: {Num: 1, Name: "Tábua", OutItem: 11, OutAmount: 1, LevelReq: 1,
			Ingredients: [CraftIngredients]CraftIngredient{{Item: 9, Amount: 2}}},
	}
}

// ---- (de)serialização da definição (editor); MESMA ordem no Lua ----
func writeCraftDef(b *Buffer, d *CraftDef) {
	b.WriteInt32(d.Num)
	b.WriteString(d.Name)
	b.WriteInt32(d.OutItem)
	b.WriteInt32(d.OutAmount)
	b.WriteInt32(d.LevelReq)
	for i := 0; i < CraftIngredients; i++ {
		b.WriteInt32(d.Ingredients[i].Item)
		b.WriteInt32(d.Ingredients[i].Amount)
	}
}

func readCraftDef(b *Buffer) *CraftDef {
	d := &CraftDef{}
	d.Num = b.ReadInt32()
	d.Name = b.ReadString()
	d.OutItem = b.ReadInt32()
	d.OutAmount = b.ReadInt32()
	d.LevelReq = b.ReadInt32()
	for i := 0; i < CraftIngredients; i++ {
		d.Ingredients[i].Item = b.ReadInt32()
		d.Ingredients[i].Amount = b.ReadInt32()
	}
	return d
}

func (g *Game) craftDefsPacket() []byte {
	b := NewBuffer()
	b.WriteInt32(S_CRAFT_DEFS)
	b.WriteInt32(MaxCrafts)
	for i := int32(1); i <= MaxCrafts; i++ {
		d := g.craftDefs[i]
		if d == nil {
			d = &CraftDef{Num: i}
		}
		writeCraftDef(b, d)
	}
	return frame(b)
}

func (g *Game) saveCraft(d *CraftDef) {
	if d == nil || d.Num < 1 || d.Num > MaxCrafts {
		return
	}
	g.craftDefs[d.Num] = d
	_ = g.store.SaveCraft(d.Num, d)
}

// doCraft fabrica a receita: valida nível e ingredientes, consome e entrega.
func (g *Game) doCraft(c *Client, num int32) {
	p := g.byClient[c]
	if p == nil {
		return
	}
	d := g.craftDefs[num]
	if d == nil || d.Name == "" || d.OutItem <= 0 {
		return
	}
	if p.level < d.LevelReq {
		p.send(actionMsg("Nível "+strconv.Itoa(int(d.LevelReq))+" p/ "+d.Name+".", p.x, p.y, colRed))
		return
	}
	// tem todos os ingredientes?
	for _, ing := range d.Ingredients {
		if ing.Item <= 0 || ing.Amount <= 0 {
			continue
		}
		if g.countItem(p, ing.Item) < ing.Amount {
			nm := "material"
			if id := g.itemDefs[ing.Item]; id != nil && id.Name != "" {
				nm = id.Name
			}
			p.send(actionMsg("Faltam: "+nm, p.x, p.y, colRed))
			return
		}
	}
	// consome e entrega
	for _, ing := range d.Ingredients {
		if ing.Item > 0 && ing.Amount > 0 {
			g.removeItemNum(p, ing.Item, ing.Amount)
		}
	}
	out := d.OutAmount
	if out < 1 {
		out = 1
	}
	if !g.giveItem(p, d.OutItem, out) {
		g.spawnMapItem(p.mapNum, d.OutItem, out, p.x, p.y) // inventário cheio: cai no chão
	}
	nm := ""
	if id := g.itemDefs[d.OutItem]; id != nil {
		nm = " " + id.Name
	}
	p.send(actionMsg("Criou "+strconv.Itoa(int(out))+nm+"!", p.x, p.y, colCyan))
}
