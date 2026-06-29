package main

// Bank = 99 slots por conta (não por personagem). Fiel ao BankRec do VB6.
// O banco só abre ao interagir com um tile BANK (AttrBank=11) — não via NPC.
// Itens 200-230 são bloqueados de depósito (itens de quest/evento, igual VB6).

const MaxBank = 99

// ---- abertura / fechamento ----

func (g *Game) openBank(p *Player) {
	bank := g.ensureBank(p)
	if bank == nil {
		return // convidado não tem banco (precisa de conta)
	}
	b := NewBuffer()
	b.WriteInt32(S_BANK)
	b.WriteInt32(MaxBank)
	for i := 0; i < MaxBank; i++ {
		if i < len(bank) {
			b.WriteInt32(bank[i].Num)
			b.WriteInt32(bank[i].Value)
		} else {
			b.WriteInt32(0)
			b.WriteInt32(0)
		}
	}
	p.send(frame(b))
	p.inBank = true
}

func (g *Game) closeBank(c *Client) {
	p := g.byClient[c]
	if p == nil || !p.inBank {
		return
	}
	p.inBank = false
	p.send(closeBankPacket())
	g.saveBankAsync(p)
}

// ---- operações ----

// depositItem move um item do inventário para o banco.
func (g *Game) depositItem(c *Client, invSlot, amount int32) {
	p := g.byClient[c]
	if p == nil || !p.inBank {
		return
	}
	if invSlot < 0 || int(invSlot) >= len(p.inv) || p.inv[invSlot].Num == 0 {
		return
	}
	s := p.inv[invSlot]
	if amount < 1 || amount > s.Value {
		amount = s.Value
	}
	// bloqueia itens 200-230 (quest/evento, igual VB6)
	if s.Num >= 200 && s.Num <= 230 {
		p.send(actionMsg("Não pode depositar este item!", p.x, p.y, colRed))
		return
	}
	def := g.itemDefs[s.Num]
	// acha um slot no banco (stacka se possível)
	bank := g.ensureBank(p)
	bankSlot := findBankSlot(bank, s.Num, isStackable(def))
	if bankSlot < 0 {
		p.send(actionMsg("Banco cheio!", p.x, p.y, colRed))
		return
	}
	bs := &bank[bankSlot]
	if isStackable(def) && bs.Num == s.Num {
		bs.Value += amount
	} else {
		*bs = InvSlot{Num: s.Num, Value: amount}
	}
	g.takeItem(p, invSlot, amount)
	g.saveBankAsync(p)
	p.send(bankPacket(bank))
	p.send(actionMsg("Depositado.", p.x, p.y, colGreen))
}

// withdrawItem retira um item do banco para o inventário.
func (g *Game) withdrawItem(c *Client, bankSlot, amount int32) {
	p := g.byClient[c]
	if p == nil || !p.inBank {
		return
	}
	bank := g.ensureBank(p)
	if bankSlot < 0 || int(bankSlot) >= len(bank) || bank[bankSlot].Num == 0 {
		return
	}
	s := bank[bankSlot]
	if amount < 1 || amount > s.Value {
		amount = s.Value
	}
	def := g.itemDefs[s.Num]
	if !g.giveItem(p, s.Num, amount) {
		p.send(actionMsg("Inventário cheio!", p.x, p.y, colRed))
		return
	}
	// se é currency e ainda sobra, reduz; senão remove o slot
	if isStackable(def) && s.Value > amount {
		bank[bankSlot].Value -= amount
	} else {
		bank[bankSlot] = InvSlot{}
	}
	g.saveBankAsync(p)
	p.send(bankPacket(bank))
	p.send(actionMsg("Retirado.", p.x, p.y, colGreen))
}

// changeBankSlots troca (ou move) dois slots do banco (drag-and-drop no cliente).
func (g *Game) changeBankSlots(c *Client, oldSlot, newSlot int32) {
	p := g.byClient[c]
	if p == nil || !p.inBank {
		return
	}
	bank := g.ensureBank(p)
	n := int32(len(bank))
	if oldSlot < 0 || newSlot < 0 || oldSlot >= n || newSlot >= n || oldSlot == newSlot {
		return
	}
	a, b := &bank[oldSlot], &bank[newSlot]
	// se ambos têm o mesmo item stackável, junta
	if a.Num != 0 && a.Num == b.Num && isStackable(g.itemDefs[a.Num]) {
		b.Value += a.Value
		*a = InvSlot{}
	} else {
		*a, *b = *b, *a
	}
	g.saveBankAsync(p)
	p.send(bankPacket(bank))
}

// ---- helpers ----

// ensureBank devolve o banco do player: persistente (na conta) ou efêmero
// (em memória) para convidados sem conta.
func (g *Game) ensureBank(p *Player) []InvSlot {
	if p.account != nil {
		if p.account.Bank == nil {
			p.account.Bank = make([]InvSlot, MaxBank)
		}
		return p.account.Bank
	}
	if p.bank == nil {
		p.bank = make([]InvSlot, MaxBank)
	}
	return p.bank
}

func findBankSlot(bank []InvSlot, itemNum int32, stackable bool) int {
	if stackable {
		for i := range bank {
			if bank[i].Num == itemNum && bank[i].Value < 2147483647 {
				return i
			}
		}
	}
	for i := range bank {
		if bank[i].Num == 0 {
			return i
		}
	}
	return -1
}

func (g *Game) saveBankAsync(p *Player) {
	if p.account == nil {
		return
	}
	snap := p.account.snapshot() // cópia no ator p/ marshal sem race
	store := g.store
	go func() {
		if err := store.SaveAccount(snap); err != nil {
			logf("erro salvando bank da conta %s: %v", snap.Login, err)
		}
	}()
}

// ---- pacotes ----

func bankPacket(bank []InvSlot) []byte {
	b := NewBuffer()
	b.WriteInt32(S_BANK)
	b.WriteInt32(MaxBank)
	for i := 0; i < MaxBank; i++ {
		if i < len(bank) {
			b.WriteInt32(bank[i].Num)
			b.WriteInt32(bank[i].Value)
		} else {
			b.WriteInt32(0)
			b.WriteInt32(0)
		}
	}
	return frame(b)
}

func closeBankPacket() []byte {
	b := NewBuffer()
	b.WriteInt32(S_CLOSE_BANK)
	return frame(b)
}
