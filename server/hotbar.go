package main

// Hotbar de 12 slots com ITENS e SPELLS (fiel ao HotbarRec/picHotbar do NIP).
// Persistida no Character; usada por tecla/clique. Substitui a antiga spellbar
// (que só tinha técnicas): aqui o jogador arrasta itens ou técnicas para os slots.

const MaxHotbar = 12

const (
	HotbarEmpty = 0
	HotbarItem  = 1
	HotbarSpell = 2
)

type HotbarSlot struct {
	Type byte  `json:"t,omitempty"`
	Num  int32 `json:"n,omitempty"`
}

func (g *Game) initHotbar(p *Player, acc *Account) {
	if acc != nil && acc.Char != nil {
		p.hotbar = acc.Char.Hotbar
	}
	// 1ª vez (hotbar vazio): popula com as spells já aprendidas, mantendo a UX
	// antiga de técnicas nas teclas numéricas.
	empty := true
	for i := 0; i < MaxHotbar; i++ {
		if p.hotbar[i].Type != HotbarEmpty {
			empty = false
			break
		}
	}
	if empty {
		for _, num := range p.spells {
			p.autoAddSpellToHotbar(num)
		}
	}
}

// hotbarChange atribui (ou limpa) um slot do hotbar (arraste do inventário/técnicas).
func (g *Game) hotbarChange(c *Client, slot int32, typ byte, num int32) {
	p := g.byClient[c]
	if p == nil || slot < 0 || int(slot) >= MaxHotbar {
		return
	}
	if (typ != HotbarItem && typ != HotbarSpell) || num <= 0 {
		typ, num = HotbarEmpty, 0
	}
	p.hotbar[slot] = HotbarSlot{Type: typ, Num: num}
	p.send(hotbarPacket(p))
	g.persistPlayer(p)
}

// hotbarUse aciona um slot: item -> usa do inventário; spell -> conjura se conhece.
func (g *Game) hotbarUse(c *Client, slot int32) {
	p := g.byClient[c]
	if p == nil || slot < 0 || int(slot) >= MaxHotbar {
		return
	}
	hs := p.hotbar[slot]
	switch hs.Type {
	case HotbarItem:
		for i, it := range p.inv {
			if it.Num == hs.Num {
				g.useItem(c, int32(i))
				return
			}
		}
		p.send(actionMsg("Você não tem esse item.", p.x, p.y, colWhite))
	case HotbarSpell:
		for _, sp := range p.spells {
			if sp == hs.Num {
				g.castSpellNum(p, hs.Num, false)
				return
			}
		}
		if p.access >= AccessDeveloper {
			g.castSpellNum(p, hs.Num, true)
			return
		}
		p.send(actionMsg("Você não conhece essa técnica inata.", p.x, p.y, colWhite))
	}
}

func hotbarPacket(p *Player) []byte {
	b := NewBuffer()
	b.WriteInt32(S_HOTBAR)
	for i := 0; i < MaxHotbar; i++ {
		b.WriteByte(p.hotbar[i].Type)
		b.WriteInt32(p.hotbar[i].Num)
	}
	return frame(b)
}

// autoAddSpellToHotbar: ao aprender uma técnica inata, coloca no 1º slot livre
// (se ainda não estiver), para manter a UX antiga nas teclas numéricas.
func (p *Player) autoAddSpellToHotbar(num int32) bool {
	for i := 0; i < MaxHotbar; i++ {
		if p.hotbar[i].Type == HotbarSpell && p.hotbar[i].Num == num {
			return false
		}
	}
	for i := 0; i < MaxHotbar; i++ {
		if p.hotbar[i].Type == HotbarEmpty {
			p.hotbar[i] = HotbarSlot{Type: HotbarSpell, Num: num}
			return true
		}
	}
	return false
}
