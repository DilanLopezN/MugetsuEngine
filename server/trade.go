package main

// Troca entre jogadores (P2P). Pedir -> aceitar -> oferecer itens (saem do
// inventário, "reservados") -> ambos confirmam -> troca atômica. Cancelar a
// qualquer momento devolve os itens. Fiel ao fluxo de trade do Eclipse/NIP.

const MaxTradeOffer = 10

type TradeOffer struct {
	Num   int32
	Value int32
}

func (g *Game) tradeRequest(c *Client, targetIdx int32) {
	p := g.byClient[c]
	if p == nil || p.tradeWith != nil {
		return
	}
	t := g.players[int(targetIdx)]
	if t == nil || t == p || t.tradeWith != nil {
		if p != nil {
			sysMsg(p, "Não é possível negociar com esse jogador agora.")
		}
		return
	}
	if t.mapNum != p.mapNum {
		sysMsg(p, "O jogador precisa estar no mesmo mapa.")
		return
	}
	t.tradeReqFrom = p
	t.send(tradeRequestPacket(int32(p.index), p.name))
	sysMsg(p, "Pedido de troca enviado a "+t.name+".")
}

func (g *Game) tradeAccept(c *Client) {
	p := g.byClient[c]
	if p == nil || p.tradeReqFrom == nil || p.tradeWith != nil {
		return
	}
	other := p.tradeReqFrom
	p.tradeReqFrom = nil
	if g.byClient[other.client] == nil || other.tradeWith != nil {
		return
	}
	p.tradeWith, other.tradeWith = other, p
	p.tradeOffer, other.tradeOffer = nil, nil
	p.tradeOK, other.tradeOK = false, false
	p.send(tradeOpenPacket(other.name))
	other.send(tradeOpenPacket(p.name))
	g.sendTradeUpdate(p)
}

func (g *Game) tradeAdd(c *Client, invSlot, amount int32) {
	p := g.byClient[c]
	if p == nil || p.tradeWith == nil {
		return
	}
	if invSlot < 0 || int(invSlot) >= len(p.inv) || p.inv[invSlot].Num == 0 {
		return
	}
	if len(p.tradeOffer) >= MaxTradeOffer {
		sysMsg(p, "Oferta cheia.")
		return
	}
	s := p.inv[invSlot]
	if amount < 1 || amount > s.Value {
		amount = s.Value
	}
	def := g.itemDefs[s.Num]
	// stacka na oferta se possível
	if isStackable(def) {
		for i := range p.tradeOffer {
			if p.tradeOffer[i].Num == s.Num {
				p.tradeOffer[i].Value += amount
				g.takeItem(p, invSlot, amount)
				g.resetTradeOK(p)
				return
			}
		}
	}
	p.tradeOffer = append(p.tradeOffer, TradeOffer{Num: s.Num, Value: amount})
	g.takeItem(p, invSlot, amount)
	g.resetTradeOK(p)
}

func (g *Game) tradeRemove(c *Client, offerSlot int32) {
	p := g.byClient[c]
	if p == nil || p.tradeWith == nil || offerSlot < 0 || int(offerSlot) >= len(p.tradeOffer) {
		return
	}
	o := p.tradeOffer[offerSlot]
	g.giveItem(p, o.Num, o.Value) // devolve ao inventário
	p.tradeOffer = append(p.tradeOffer[:offerSlot], p.tradeOffer[offerSlot+1:]...)
	g.resetTradeOK(p)
}

// qualquer mudança na oferta zera as confirmações (anti-golpe).
func (g *Game) resetTradeOK(p *Player) {
	p.tradeOK = false
	if p.tradeWith != nil {
		p.tradeWith.tradeOK = false
	}
	g.sendTradeUpdate(p)
}

func (g *Game) tradeConfirm(c *Client) {
	p := g.byClient[c]
	if p == nil || p.tradeWith == nil {
		return
	}
	p.tradeOK = true
	g.sendTradeUpdate(p) // atualiza sem zerar (resetTradeOK só em mudança de oferta)
	if p.tradeWith.tradeOK {
		g.executeTrade(p, p.tradeWith)
	}
}

// canReceive: o player consegue receber TODAS estas ofertas sem estourar o
// inventário? (stackável existente não gasta slot; o resto gasta 1 cada.)
func (g *Game) canReceive(p *Player, offers []TradeOffer) bool {
	free := 0
	for i := range p.inv {
		if p.inv[i].Num == 0 {
			free++
		}
	}
	need := 0
	for _, o := range offers {
		stack := false
		if isStackable(g.itemDefs[o.Num]) {
			for i := range p.inv {
				if p.inv[i].Num == o.Num {
					stack = true
					break
				}
			}
		}
		if !stack {
			need++
		}
	}
	return need <= free
}

func (g *Game) executeTrade(a, b *Player) {
	// as ofertas já saíram dos inventários, mas o RECEPTOR pode estar cheio de
	// outros itens — sem checar, giveItem falharia e o item sumiria. Aborta a
	// troca (mantém aberta) se algum lado não tem espaço.
	if !g.canReceive(b, a.tradeOffer) || !g.canReceive(a, b.tradeOffer) {
		sysMsg(a, "Sem espaço no inventário para concluir a troca.")
		sysMsg(b, "Sem espaço no inventário para concluir a troca.")
		a.tradeOK, b.tradeOK = false, false
		g.sendTradeUpdate(a)
		return
	}
	// entrega cruzada
	for _, o := range a.tradeOffer {
		g.giveItem(b, o.Num, o.Value)
	}
	for _, o := range b.tradeOffer {
		g.giveItem(a, o.Num, o.Value)
	}
	a.tradeOffer, b.tradeOffer = nil, nil
	a.tradeWith, b.tradeWith = nil, nil
	a.tradeOK, b.tradeOK = false, false
	a.send(tradeClosePacket())
	b.send(tradeClosePacket())
	sysMsg(a, "Troca concluída!")
	sysMsg(b, "Troca concluída!")
}

func (g *Game) tradeCancel(c *Client) {
	p := g.byClient[c]
	if p == nil {
		return
	}
	g.endTrade(p)
}

// endTrade devolve as ofertas e fecha a troca dos dois lados.
func (g *Game) endTrade(p *Player) {
	other := p.tradeWith
	for _, o := range p.tradeOffer {
		g.giveItem(p, o.Num, o.Value)
	}
	p.tradeOffer = nil
	p.tradeWith = nil
	p.tradeOK = false
	p.send(tradeClosePacket())
	if other != nil {
		for _, o := range other.tradeOffer {
			g.giveItem(other, o.Num, o.Value)
		}
		other.tradeOffer = nil
		other.tradeWith = nil
		other.tradeOK = false
		other.send(tradeClosePacket())
		sysMsg(other, "A troca foi cancelada.")
	}
}

func (g *Game) sendTradeUpdate(p *Player) {
	if p.tradeWith == nil {
		return
	}
	p.send(tradeUpdatePacket(p.tradeOffer, p.tradeWith.tradeOffer, p.tradeOK, p.tradeWith.tradeOK))
	o := p.tradeWith
	o.send(tradeUpdatePacket(o.tradeOffer, p.tradeOffer, o.tradeOK, p.tradeOK))
}

// ---- pacotes ----
func tradeRequestPacket(fromIdx int32, fromName string) []byte {
	b := NewBuffer()
	b.WriteInt32(S_TRADE_REQUEST)
	b.WriteInt32(fromIdx)
	b.WriteString(fromName)
	return frame(b)
}

func tradeOpenPacket(partner string) []byte {
	b := NewBuffer()
	b.WriteInt32(S_TRADE_OPEN)
	b.WriteString(partner)
	return frame(b)
}

func writeOffer(b *Buffer, offer []TradeOffer) {
	b.WriteInt32(int32(len(offer)))
	for _, o := range offer {
		b.WriteInt32(o.Num)
		b.WriteInt32(o.Value)
	}
}

func tradeUpdatePacket(mine, theirs []TradeOffer, myOK, theirOK bool) []byte {
	b := NewBuffer()
	b.WriteInt32(S_TRADE_UPDATE)
	writeOffer(b, mine)
	writeOffer(b, theirs)
	b.WriteByte(boolByte(myOK))
	b.WriteByte(boolByte(theirOK))
	return frame(b)
}

func tradeClosePacket() []byte {
	b := NewBuffer()
	b.WriteInt32(S_TRADE_CLOSE)
	return frame(b)
}

func boolByte(v bool) byte {
	if v {
		return 1
	}
	return 0
}
