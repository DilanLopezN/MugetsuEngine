package main

// Lojas (ShopDef = porta do ShopRec do modTypes.bas). Um NPC lojista (behaviour
// Shopkeeper) com Shop>0 abre a loja ao interagir. Cada loja tem trades:
// "leve Item x ItemValue pagando CostItem x CostValue". BuyRate = % do preço
// que a loja paga ao comprar itens do jogador.

import "strconv"

const (
	MaxShops  = 255
	MaxTrades = 30 // ≥ MAX_TRADES do NIP
)

type ShopTrade struct {
	Item      int32 `json:"item"`
	ItemValue int32 `json:"itemValue"`
	CostItem  int32 `json:"costItem"`
	CostValue int32 `json:"costValue"`
}

type ShopDef struct {
	Num     int32                `json:"num"`
	Name    string               `json:"name"`
	BuyRate int32                `json:"buyRate"`
	Trades  [MaxTrades]ShopTrade `json:"trades"`
}

func defaultShopDefs() map[int32]*ShopDef {
	s := &ShopDef{Num: 1, Name: "Loja Ninja", BuyRate: 50}
	// vende com Ryo (item 3) como moeda
	s.Trades[0] = ShopTrade{Item: 1, ItemValue: 1, CostItem: 3, CostValue: 10} // Kunai
	s.Trades[1] = ShopTrade{Item: 2, ItemValue: 1, CostItem: 3, CostValue: 25} // Poção de Vida
	s.Trades[2] = ShopTrade{Item: 7, ItemValue: 1, CostItem: 3, CostValue: 20} // Poção de Chakra
	s.Trades[3] = ShopTrade{Item: 4, ItemValue: 1, CostItem: 3, CostValue: 60} // Colete Ninja
	s.Trades[4] = ShopTrade{Item: 5, ItemValue: 1, CostItem: 3, CostValue: 40} // Bandana
	s.Trades[5] = ShopTrade{Item: 8, ItemValue: 1, CostItem: 3, CostValue: 30} // Pílula Ninja
	return map[int32]*ShopDef{1: s}
}

// (de)serialização — MESMA ordem do cliente (shopeditor.lua)
func writeShopDef(b *Buffer, d *ShopDef) {
	b.WriteInt32(d.Num)
	b.WriteString(d.Name)
	b.WriteInt32(d.BuyRate)
	for i := 0; i < MaxTrades; i++ {
		t := d.Trades[i]
		b.WriteInt32(t.Item)
		b.WriteInt32(t.ItemValue)
		b.WriteInt32(t.CostItem)
		b.WriteInt32(t.CostValue)
	}
}

func readShopDef(b *Buffer) *ShopDef {
	d := &ShopDef{}
	d.Num = b.ReadInt32()
	d.Name = b.ReadString()
	d.BuyRate = b.ReadInt32()
	for i := 0; i < MaxTrades; i++ {
		d.Trades[i] = ShopTrade{b.ReadInt32(), b.ReadInt32(), b.ReadInt32(), b.ReadInt32()}
	}
	return d
}

func (g *Game) shopDefsPacket() []byte {
	b := NewBuffer()
	b.WriteInt32(S_SHOP_DEFS)
	b.WriteInt32(MaxShops)
	for i := int32(1); i <= MaxShops; i++ {
		d := g.shopDefs[i]
		if d == nil {
			d = &ShopDef{Num: i}
		}
		writeShopDef(b, d)
	}
	return frame(b)
}

func (g *Game) saveShop(d *ShopDef) {
	if d == nil || d.Num < 1 || d.Num > MaxShops {
		return
	}
	if existing := g.shopDefs[d.Num]; existing != nil {
		*existing = *d
	} else {
		g.shopDefs[d.Num] = d
	}
	cp := *g.shopDefs[d.Num]
	store := g.store
	go func() {
		if err := store.SaveShop(cp.Num, &cp); err != nil {
			logf("erro salvando loja %d: %v", cp.Num, err)
		}
	}()
	logf("loja %d (%s) salva", d.Num, d.Name)
}

// pacote da loja aberta (o cliente resolve nomes/ícones via catálogo de itens)
func (g *Game) openShopPacket(shopNum int32) []byte {
	d := g.shopDefs[shopNum]
	b := NewBuffer()
	b.WriteInt32(S_OPEN_SHOP)
	b.WriteInt32(shopNum)
	if d == nil {
		b.WriteString("")
		b.WriteInt32(0)
		b.WriteInt32(0)
		return frame(b)
	}
	b.WriteString(d.Name)
	b.WriteInt32(d.BuyRate)
	b.WriteInt32(MaxTrades)
	for i := 0; i < MaxTrades; i++ {
		t := d.Trades[i]
		b.WriteInt32(t.Item)
		b.WriteInt32(t.ItemValue)
		b.WriteInt32(t.CostItem)
		b.WriteInt32(t.CostValue)
	}
	return frame(b)
}

// ---- helpers de inventário por número de item ----
func (g *Game) countItem(p *Player, num int32) int32 {
	var n int32
	for i := range p.inv {
		if p.inv[i].Num == num {
			n += p.inv[i].Value
		}
	}
	return n
}

func (g *Game) removeItemNum(p *Player, num, amount int32) bool {
	if g.countItem(p, num) < amount {
		return false
	}
	for i := range p.inv {
		if amount <= 0 {
			break
		}
		if p.inv[i].Num == num {
			take := p.inv[i].Value
			if take > amount {
				take = amount
			}
			p.inv[i].Value -= take
			amount -= take
			if p.inv[i].Value <= 0 {
				p.inv[i] = InvSlot{}
			}
			p.send(invSlotPacket(int32(i), &p.inv[i]))
		}
	}
	return true
}

// moeda padrão: 1º item do tipo Currency, fallback 3 (Ryo)
func (g *Game) currencyItem() int32 {
	for i := int32(1); i <= MaxItems; i++ {
		if d := g.itemDefs[i]; d != nil && d.Type == ItemTypeCurrency {
			return i
		}
	}
	return 3
}

// ---- abrir / fechar / interagir ----
func (g *Game) interact(c *Client) {
	p := g.byClient[c]
	if p == nil {
		return
	}
	tx, ty := TargetTile(int(p.x), int(p.y), p.dir)

	// primeiro: NPC à frente. Quest tem prioridade (oferta/entrega); senão, loja.
	for _, n := range g.mapNpcs[p.mapNum] {
		if n.alive && int(n.x) == tx && int(n.y) == ty {
			if g.npcQuestInteract(p, n.def.Num) {
				return // ofereceu ou recebeu uma missão
			}
			if n.def.Behaviour == NpcShopkeeper && n.def.Shop > 0 {
				g.openShop(p, n.def.Shop)
			}
			return
		}
	}

	// segundo: tile BANK à frente (abre o banco)
	m := g.world.GetMap(p.mapNum)
	if m != nil && m.InBounds(tx, ty) {
		tile := m.Tiles[tx][ty]
		if tile.Type == AttrBank {
			g.openBank(p)
		} else if tile.Type == AttrShop && tile.Data1 > 0 {
			g.openShop(p, tile.Data1) // loja por tile (sem precisar de NPC lojista)
		}
	}
}

func (g *Game) openShop(p *Player, shopNum int32) {
	if g.shopDefs[shopNum] == nil {
		return
	}
	p.inShop = shopNum
	p.send(g.openShopPacket(shopNum))
}

func (g *Game) closeShop(c *Client) {
	if p := g.byClient[c]; p != nil && p.inShop > 0 {
		p.inShop = 0
		p.send(closeShopPacket())
	}
}

func closeShopPacket() []byte {
	b := NewBuffer()
	b.WriteInt32(S_CLOSE_SHOP)
	return frame(b)
}

// ---- comprar / vender ----
func (g *Game) buyItem(c *Client, tradeSlot int32) {
	p := g.byClient[c]
	if p == nil || p.inShop < 1 || tradeSlot < 0 || int(tradeSlot) >= MaxTrades {
		return
	}
	shop := g.shopDefs[p.inShop]
	if shop == nil {
		return
	}
	tr := shop.Trades[tradeSlot]
	if tr.Item < 1 || g.itemDefs[tr.Item] == nil {
		return
	}
	if tr.CostItem > 0 && tr.CostValue > 0 && g.countItem(p, tr.CostItem) < tr.CostValue {
		p.send(actionMsg("Recursos insuficientes.", p.x, p.y, colRed))
		return
	}
	qty := tr.ItemValue
	if qty < 1 {
		qty = 1
	}
	if !g.giveItem(p, tr.Item, qty) { // checa espaço dando o item primeiro
		p.send(actionMsg("Inventário cheio.", p.x, p.y, colRed))
		return
	}
	if tr.CostItem > 0 && tr.CostValue > 0 {
		g.removeItemNum(p, tr.CostItem, tr.CostValue)
	}
	p.send(actionMsg("Comprou "+g.itemDefs[tr.Item].Name, p.x, p.y, colGreen))
}

func (g *Game) sellItem(c *Client, invSlot int32) {
	p := g.byClient[c]
	if p == nil || p.inShop < 1 || invSlot < 0 || int(invSlot) >= len(p.inv) {
		return
	}
	s := p.inv[invSlot]
	if s.Num == 0 {
		return
	}
	def := g.itemDefs[s.Num]
	if def == nil {
		return
	}
	cur := g.currencyItem()
	if s.Num == cur {
		p.send(actionMsg("Não dá pra vender moeda.", p.x, p.y, colWhite))
		return
	}
	rate := int32(100)
	if shop := g.shopDefs[p.inShop]; shop != nil && shop.BuyRate > 0 {
		rate = shop.BuyRate
	}
	price := def.Price * s.Value * rate / 100
	g.takeItem(p, invSlot, s.Value) // vende a pilha toda
	if price > 0 {
		g.giveItem(p, cur, price)
	}
	p.send(actionMsg("Vendeu "+def.Name+" (+"+strconv.Itoa(int(price))+")", p.x, p.y, colYellow))
}
