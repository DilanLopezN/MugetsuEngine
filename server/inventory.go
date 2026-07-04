package main

// Inventário do player + itens no chão (MapItem) + drop de NPC.
// Porta funcional do PlayerRec.Inv / MapItemRec do VB6 (não 1:1).
// Tudo roda na goroutine do jogo (sem locks).

import "math/rand"

const MaxInv = 35 // slots de inventário (≥ MAX_INV do NIP; sem cap herdado da VB6)

// InvSlot = um slot do inventário (Num 0 = vazio).
type InvSlot struct {
	Num   int32 `json:"num"`
	Value int32 `json:"value"` // quantidade (stack) ou 1
}

// MapItem = item largado/dropado no chão de um mapa.
type MapItem struct {
	slot      int32 // id único por mapa (p/ o cliente referenciar)
	num       int32
	value     int32
	x, y      int32
	spawnedMs int64
}

// stackável = moeda, consumível e itens genéricos/matéria-prima (madeira, etc.).
// Equipamentos/chaves/spells ocupam 1 slot cada (não empilham).
func isStackable(def *ItemDef) bool {
	return def != nil && (def.Type == ItemTypeNone || def.Type == ItemTypeCurrency || def.Type == ItemTypeConsume)
}

func (g *Game) initInventory(p *Player, acc *Account) {
	p.inv = make([]InvSlot, MaxInv)
	if acc != nil && acc.Char != nil {
		for i := 0; i < MaxInv && i < len(acc.Char.Inventory); i++ {
			p.inv[i] = acc.Char.Inventory[i]
		}
	}
}

// giveItem adiciona ao inventário (stacka se possível). Retorna false se cheio.
func (g *Game) giveItem(p *Player, num, value int32) bool {
	def := g.itemDefs[num]
	if def == nil || num < 1 {
		return false
	}
	if value < 1 {
		value = 1
	}
	if isStackable(def) {
		for i := range p.inv {
			if p.inv[i].Num == num {
				p.inv[i].Value += value
				p.send(invSlotPacket(int32(i), &p.inv[i]))
				return true
			}
		}
	}
	for i := range p.inv {
		if p.inv[i].Num == 0 {
			p.inv[i] = InvSlot{Num: num, Value: value}
			p.send(invSlotPacket(int32(i), &p.inv[i]))
			return true
		}
	}
	return false // cheio
}

// takeItem remove amount do slot (tudo se amount<=0 ou >= que tem).
func (g *Game) takeItem(p *Player, slot, amount int32) bool {
	if slot < 0 || int(slot) >= len(p.inv) || p.inv[slot].Num == 0 {
		return false
	}
	s := &p.inv[slot]
	if amount < 1 || amount >= s.Value {
		*s = InvSlot{}
	} else {
		s.Value -= amount
	}
	p.send(invSlotPacket(slot, s))
	return true
}

// ---- itens no chão ----
// spawnMapItems coloca no chão os itens dos tiles AttrItem (Data1=item, Data2=qtd),
// uma vez por mapa (como NPCs/recursos). Fiel ao TILE_TYPE_ITEM do VB6.
func (g *Game) spawnMapItems(mapNum int32) {
	if g.itemSpawnedMaps[mapNum] {
		return
	}
	g.itemSpawnedMaps[mapNum] = true
	m := g.world.GetMap(mapNum)
	if m == nil {
		return
	}
	for x := 0; x <= int(m.MaxX); x++ {
		for y := 0; y <= int(m.MaxY); y++ {
			t := m.Tiles[x][y]
			if t.Type == AttrItem && t.Data1 > 0 {
				qty := t.Data2
				if qty < 1 {
					qty = 1
				}
				g.spawnMapItem(mapNum, t.Data1, qty, int32(x), int32(y))
			}
		}
	}
}

func (g *Game) spawnMapItem(mapNum, num, value, x, y int32) {
	if g.itemDefs[num] == nil {
		return
	}
	if value < 1 {
		value = 1
	}
	g.mapItemSeq[mapNum]++
	it := &MapItem{slot: g.mapItemSeq[mapNum], num: num, value: value, x: x, y: y, spawnedMs: nowMs()}
	g.mapItems[mapNum] = append(g.mapItems[mapNum], it)
	g.toMap(mapNum, mapItemSpawnPacket(it), nil)
}

// tryPickup pega o item do chão sob o player (chamado após mover).
func (g *Game) tryPickup(p *Player) {
	items := g.mapItems[p.mapNum]
	for i, it := range items {
		if it.x == p.x && it.y == p.y {
			if g.giveItem(p, it.num, it.value) {
				g.mapItems[p.mapNum] = append(items[:i], items[i+1:]...)
				g.toMap(p.mapNum, mapItemRemovePacket(it.slot), nil)
				p.send(actionMsg("+"+g.itemDefs[it.num].Name, p.x, p.y, colGreen))
			} else {
				p.send(actionMsg("Inventário cheio!", p.x, p.y, colRed))
			}
			return // um por vez
		}
	}
}

// rollNpcDrop rola o drop quando o NPC morre (DropChance = 1/N).
func (g *Game) rollNpcDrop(mapNum int32, n *MapNpc) {
	d := n.def
	if d.DropItem < 1 || d.DropChance < 1 {
		return
	}
	if rand.Int31n(d.DropChance) != 0 {
		return
	}
	g.spawnMapItem(mapNum, d.DropItem, d.DropItemValue, n.x, n.y)
}

// moveInv troca (ou move) o item entre dois slots do inventário (drag-and-drop).
func (g *Game) moveInv(c *Client, from, to int32) {
	p := g.byClient[c]
	if p == nil {
		return
	}
	n := int32(len(p.inv))
	if from < 0 || to < 0 || from >= n || to >= n || from == to {
		return
	}
	// se ambos têm o mesmo item stackável, junta as pilhas
	a, b := &p.inv[from], &p.inv[to]
	if a.Num != 0 && a.Num == b.Num && isStackable(g.itemDefs[a.Num]) {
		b.Value += a.Value
		*a = InvSlot{}
	} else {
		*a, *b = *b, *a // troca os dois slots
	}
	p.send(invSlotPacket(from, &p.inv[from]))
	p.send(invSlotPacket(to, &p.inv[to]))
}

// ---- comandos do player ----
func (g *Game) dropItem(c *Client, slot, amount int32) {
	p := g.byClient[c]
	if p == nil || slot < 0 || int(slot) >= len(p.inv) {
		return
	}
	s := p.inv[slot]
	if s.Num == 0 {
		return
	}
	if amount < 1 || amount > s.Value {
		amount = s.Value
	}
	g.takeItem(p, slot, amount)
	g.spawnMapItem(p.mapNum, s.Num, amount, p.x, p.y)
}

func (g *Game) useItem(c *Client, slot int32) {
	p := g.byClient[c]
	if p == nil || slot < 0 || int(slot) >= len(p.inv) {
		return
	}
	s := p.inv[slot]
	if s.Num == 0 {
		return
	}
	def := g.itemDefs[s.Num]
	if def == nil {
		return
	}
	// equipamento: usar = equipar (fiel ao VB6: double-click equipa)
	if def.Type >= ItemTypeWeapon && def.Type <= ItemTypeShield {
		g.equipItem(c, slot)
		return
	}
	// pergaminho de técnica inata: aprende a spell e consome
	if def.Type == ItemTypeSpell {
		if def.CastSpell > 0 && g.learnSpell(p, def.CastSpell) {
			g.takeItem(p, slot, 1)
			name := "técnica inata"
			if sd := g.spellDefs[def.CastSpell]; sd != nil {
				name = sd.Name
			}
			p.send(actionMsg("Aprendeu "+name+"!", p.x, p.y, colGreen))
		} else {
			p.send(actionMsg("Você já conhece esta técnica inata.", p.x, p.y, colWhite))
		}
		return
	}
	// item de script: dispara o script (Data1=nº, Data2=arg) e consome
	if def.Type == ItemTypeScript {
		g.runScript(p, def.Data1, def.Data2)
		g.takeItem(p, slot, 1)
		return
	}
	if def.Type != ItemTypeConsume {
		p.send(actionMsg("Não dá pra usar isso ainda.", p.x, p.y, colWhite))
		return
	}
	used := false
	if def.AddHP > 0 && p.hp < p.maxHp {
		p.hp += def.AddHP
		if p.hp > p.maxHp {
			p.hp = p.maxHp
		}
		used = true
	}
	if def.AddMP > 0 && p.mp < p.maxMp {
		p.mp += def.AddMP
		if p.mp > p.maxMp {
			p.mp = p.maxMp
		}
		used = true
	}
	if def.AddEXP > 0 {
		g.giveExp(p, def.AddEXP)
		used = true
	}
	if !used {
		return
	}
	g.takeItem(p, slot, 1)
	p.send(vitalsPacket(p))
	g.toMap(p.mapNum, playerVitalsPacket(p), p)
	p.send(actionMsg("Usou "+def.Name, p.x, p.y, colCyan))
}

// ---- pacotes ----
func inventoryPacket(p *Player) []byte {
	b := NewBuffer()
	b.WriteInt32(S_INVENTORY)
	b.WriteInt32(int32(len(p.inv)))
	for i := range p.inv {
		b.WriteInt32(p.inv[i].Num)
		b.WriteInt32(p.inv[i].Value)
	}
	return frame(b)
}

func invSlotPacket(idx int32, s *InvSlot) []byte {
	b := NewBuffer()
	b.WriteInt32(S_INV_SLOT)
	b.WriteInt32(idx)
	b.WriteInt32(s.Num)
	b.WriteInt32(s.Value)
	return frame(b)
}

func (g *Game) mapItemsPacket(mapNum int32) []byte {
	items := g.mapItems[mapNum]
	b := NewBuffer()
	b.WriteInt32(S_MAP_ITEMS)
	b.WriteInt32(int32(len(items)))
	for _, it := range items {
		b.WriteInt32(it.slot)
		b.WriteInt32(it.num)
		b.WriteInt32(it.value)
		b.WriteInt32(it.x)
		b.WriteInt32(it.y)
	}
	return frame(b)
}

func mapItemSpawnPacket(it *MapItem) []byte {
	b := NewBuffer()
	b.WriteInt32(S_MAP_ITEM_SPAWN)
	b.WriteInt32(it.slot)
	b.WriteInt32(it.num)
	b.WriteInt32(it.value)
	b.WriteInt32(it.x)
	b.WriteInt32(it.y)
	return frame(b)
}

func mapItemRemovePacket(slot int32) []byte {
	b := NewBuffer()
	b.WriteInt32(S_MAP_ITEM_REMOVE)
	b.WriteInt32(slot)
	return frame(b)
}
